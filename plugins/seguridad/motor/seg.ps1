<#
  Motor de /seg-codigo (mod «seguridad»). Solo lee el proyecto; escribe únicamente en
  <proyecto>/.seguridad/ (registro.tsv, por-resolver.md e informes/).

  Uso a mano (desde la carpeta del proyecto):
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File <mod>/motor/seg.ps1
    ... -Accion estado
    ... -Accion informe [-Filtro completo|no-cumple|resueltos|<norma>]
    ... -Accion marcar -Regla SEG-00001 -Resultado N/A -Nota "motivo"
    ... -Accion buscar -Texto "contraseña"
    ... -Accion reglas            (valida las reglas)
  -Json: salida JSON en ASCII (la usa el mod). -Crudo: resultados sin registrar (pruebas).
#>
[CmdletBinding()]
param(
    [ValidateSet('analizar', 'estado', 'informe', 'marcar', 'buscar', 'reglas')]
    [string]$Accion = 'analizar',
    [string]$Ruta = '.',
    [string]$Filtro = 'completo',
    [string]$Regla = '',
    [string]$Resultado = '',
    [string]$Nota = '',
    [string]$Texto = '',
    [string]$CarpetaReglas = '',
    [string]$Datos = '',
    [string]$SoloRegla = '',
    [switch]$Crudo,
    [switch]$SinGit,
    [switch]$Json
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2.0
$lib = Join-Path $PSScriptRoot 'lib'
foreach ($m in 'comun', 'reglas', 'proyecto', 'comprobaciones', 'especiales', 'registro', 'salida') { . (Join-Path $lib "$m.ps1") }

function Version-Motor {
    $pj = Join-Path (Split-Path $PSScriptRoot -Parent) '.claude-plugin/plugin.json'
    try { return [string](ConvertFrom-Json -InputObject (Leer-Texto $pj)).version } catch { return '0.0.0' }
}

function Leer-Alias {
    param([string]$Carpeta)
    $a = @{}
    if (-not $Carpeta) { return $a }
    $f = Join-Path $Carpeta 'alias.tsv'
    if (-not [System.IO.File]::Exists($f)) { return $a }
    foreach ($l in ((Leer-Texto $f) -split "\r?\n")) {
        if ($l -match '^\s*#' -or $l -notmatch '^\s*(\S+)\t+(.+?)\s*$') { continue }
        $a[$Matches[1]] = $Matches[2]
    }
    return $a
}

function Emitir {
    param($Objeto)
    if ($Json) { [Console]::Out.Write((Convertir-JsonAscii $Objeto)); return }
    if ($Objeto.Contains('texto') -and $Objeto['texto']) { Write-Output $Objeto['texto'] }
    elseif ($Objeto.Contains('error')) { Write-Output "Error: $($Objeto['error'])" }
    else { Write-Output (ConvertTo-Json -InputObject $Objeto -Depth 12) }
}

$script:VersionMotor = Version-Motor
$script:CarpetaMod = if ($CarpetaReglas) { $CarpetaReglas } else { Join-Path (Split-Path $PSScriptRoot -Parent) 'reglas' }

function Preparar {
    $P = Abrir-Proyecto $Ruta -SinGit:$SinGit
    $carga = Cargar-Reglas $script:CarpetaMod (Join-Path $P.Raiz '.seguridad/reglas') $script:VersionMotor
    return @{ P = $P; Carga = $carga }
}

function Evaluar-Todo {
    param($P, $Carga)
    $evals = [System.Collections.Generic.List[object]]::new()
    foreach ($r in $Carga.Reglas.Values) {
        if ($r.Estado -eq 'retirada' -or $r.Nivel -eq 'off') { continue }
        if ($SoloRegla -and $r.Id -ne $SoloRegla) { continue }
        $tieneCodigo = @($r.Comprobaciones | Where-Object { (Ambito-Comprobacion $_) -eq 'codigo' }).Count -gt 0
        if (-not $tieneCodigo) { continue }
        $evals.Add((Evaluar-Regla $P $r))
    }
    return , $evals
}

function Avisos-Proyecto {
    param($P, $Carga)
    $av = @()
    if ($P.EsGit) {
        $ign = Invocar-Git $P.Raiz @('check-ignore', '-q', '.seguridad/registro.tsv')
        if ($ign.Codigo -ne 0) { $av += 'Añade «.seguridad/» a .gitignore: guarda resultados de seguridad que no deben ir al repositorio.' }
    }
    foreach ($e in $Carga.Errores) { $av += "Regla con errores (no se ha usado): $e" }
    foreach ($d in $Carga.Desactivadas) { $av += "Desactivada en este proyecto: $d" }
    return , $av
}

function Accion-Analizar {
    param([switch]$SinTexto)
    $x = Preparar
    $P = $x.P
    $evals = Evaluar-Todo $P $x.Carga
    $fecha = (Get-Date).ToString($script:FormatoFecha)
    if ($Crudo) {
        foreach ($e in $evals) { $e.Efectivo = $e.Estado; $e.Marca = '' }
        $reglas = @($evals | ForEach-Object {
                [ordered]@{
                    id = $_.Regla.Id; estado = $_.Estado; mostrado = (Estado-Mostrado $_); huella = $_.Huella; truncado = [bool]$_.Truncado
                    hallazgos = @($_.Hallazgos | ForEach-Object { [ordered]@{ comprobacion = $_.Comprobacion; fichero = $_.Fichero; linea = $_.Linea; mensaje = $_.Mensaje; fragmento = $_.Fragmento; estado = $_.Estado } })
                }
            })
        return [ordered]@{ ok = $true; accion = 'crudo'; pilas = @($P.Pilas); etiquetas = @($P.Etiquetas | Sort-Object); webs = @($P.Webs | ForEach-Object { "$($_.Raiz)|$($_.Pila)|$(@($_.Publicadas | ForEach-Object { $_.Fichero }) -join ',')" }); errores = @($x.Carga.Errores); reglas = $reglas }
    }
    $dirSeg = Join-Path $P.Raiz '.seguridad'
    $rutaReg = Join-Path $dirSeg 'registro.tsv'
    $rutaPR = Join-Path $dirSeg 'por-resolver.md'
    $registro = Leer-Registro $rutaReg
    $nuevas = Calcular-Registro $evals $registro $fecha $P.Commit
    $cuenta = Contar-Estados $evals
    $resumenAnalisis = "Análisis: $($evals.Count) reglas · " + ((@('NC', 'P', '?', 'SV', 'C', 'N/A') | Where-Object { $cuenta[$_] -gt 0 } | ForEach-Object { "$($cuenta[$_]) $_" }) -join ' · ')
    if ($P.Commit) { $resumenAnalisis += " · commit $($P.Commit)" }
    $todas = [System.Collections.Generic.List[object]]::new()
    $todas.Add((Nueva-Entrada $fecha '*' $script:VersionMotor '-' '-' '' $resumenAnalisis 'análisis'))
    foreach ($n in $nuevas) { $todas.Add($n) }
    Anadir-Registro $rutaReg $todas
    Escribir-Texto $rutaPR (Texto-PorResolver $P $evals $fecha $script:VersionMotor)
    $avisos = Avisos-Proyecto $P $x.Carga
    $estados = [ordered]@{}
    foreach ($e in $evals) { $estados[$e.Regla.Id] = Estado-Mostrado $e }
    $relPR = '.seguridad/por-resolver.md'
    $salida = [ordered]@{
        ok = $true; accion = 'analizar'
        texto = $(if ($SinTexto) { '' } else { Texto-Resumen $P $evals $fecha (Join-Path $P.Raiz $relPR) $avisos })
        contexto = (Nota-Modelo $P $evals $fecha (Join-Path $P.Raiz $relPR))
        resumen = $cuenta
        estados = $estados
        ficheros = [ordered]@{ registro = $rutaReg; porResolver = $rutaPR }
    }
    return @{ Salida = $salida; P = $P; Evals = $evals; Registro = (Leer-Registro $rutaReg); Fecha = $fecha }
}

function Accion-Estado {
    $P = Abrir-Proyecto $Ruta -SinGit:$SinGit
    $rutaReg = Join-Path $P.Raiz '.seguridad/registro.tsv'
    $reg = Leer-Registro $rutaReg
    if ($reg.Count -eq 0) { return [ordered]@{ ok = $true; accion = 'estado'; texto = "Aún no hay ningún análisis de $($P.Nombre). Usa /seg-codigo para hacer el primero." } }
    $ult = Ultimas-PorRegla $reg
    $analisis = @($reg | Where-Object { $_.Regla -eq '*' }) | Select-Object -Last 1
    # Lo mismo que enseña el análisis: un «cumple» de una regla sin verificar sale como «sin verificar»
    $carga = Cargar-Reglas $script:CarpetaMod (Join-Path $P.Raiz '.seguridad/reglas') $script:VersionMotor
    $c = [ordered]@{ 'NC' = 0; 'P' = 0; '?' = 0; 'SV' = 0; 'C' = 0; 'N/A' = 0 }
    foreach ($k in $ult.Keys) {
        $a = $ult[$k].Ahora
        if ($a -eq 'C' -and $carga.Reglas.Contains($k)) {
            $r = $carga.Reglas[$k]
            $a = Estado-Mostrado @{ Regla = $r; Efectivo = 'C'; Pilas = (Pilas-Aplicables $P $r.Aplica) }
        }
        if ($c.Contains($a)) { $c[$a]++ }
    }
    $fecha = if ($null -ne $analisis) { $analisis.Fecha } else { '?' }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("Seguridad del código · $($P.Nombre) · último análisis: $fecha")
    [void]$sb.AppendLine((Linea-Recuento $c))
    foreach ($k in ($ult.Keys | Sort-Object)) {
        $u = $ult[$k]
        if ($u.Ahora -notin @('NC', 'P', '?')) { continue }
        [void]$sb.AppendLine("$($script:Simbolos[$u.Ahora]) $k desde $($u.Fecha): $($u.Detalle)")
    }
    [void]$sb.AppendLine('Para analizar de nuevo: /seg-codigo · detalle en .seguridad/por-resolver.md')
    return [ordered]@{ ok = $true; accion = 'estado'; texto = $sb.ToString().TrimEnd() }
}

function Accion-Informe {
    $r = Accion-Analizar -SinTexto
    $alias = Leer-Alias $Datos
    $txt = Texto-Informe $r.P $r.Evals $r.Registro $r.Fecha $Filtro $alias $script:VersionMotor
    $sufijo = if ((Normalizar $Filtro) -eq 'completo') { '' } else { '-' + ((Normalizar $Filtro) -replace '[^a-z0-9\-]', '') }
    $rel = ".seguridad/informes/$((Get-Date).ToString('yyyy-MM-dd'))$sufijo.md"
    $abs = Join-Path $r.P.Raiz $rel
    Escribir-Texto $abs $txt
    $cuenta = Contar-Estados $r.Evals
    return [ordered]@{
        ok = $true; accion = 'informe'
        texto = "Informe ($Filtro) de $($r.P.Nombre): $abs`n$(Linea-Recuento $cuenta)`nEs confidencial: no lo subas a ningún repositorio. Si lo quieres en Word o PDF, pídeselo a Claude."
        contexto = $null
        ficheros = [ordered]@{ informe = $abs }
    }
}

function Accion-Marcar {
    if ($Regla -notmatch $script:ReIdRegla) { throw "Indica la regla: /seg-codigo marcar SEG-00001 <C|NC|P|N/A|nota> ""motivo""" }
    $res = $Resultado.Trim()
    if ($res -ieq 'NA') { $res = 'N/A' }
    if ($res -ieq 'nota') { $res = 'nota' } else { $res = $res.ToUpperInvariant() }
    if ($res -notin @('C', 'NC', 'P', 'N/A', 'nota')) { throw "Resultado «$Resultado» no válido: C, NC, P, N/A o nota" }
    if (-not $Nota.Trim()) { throw 'Falta el motivo entre comillas: queda en el registro.' }
    $x = Preparar
    if (-not $x.Carga.Reglas.Contains($Regla)) { throw "No existe la regla $Regla" }
    $ev = Evaluar-Regla $x.P $x.Carga.Reglas[$Regla]
    $rutaReg = Join-Path $x.P.Raiz '.seguridad/registro.tsv'
    $reg = Leer-Registro $rutaReg
    $ult = Ultimas-PorRegla $reg
    $antes = if ($ult.ContainsKey($Regla)) { $ult[$Regla].Ahora } else { $ev.Estado }
    $ahora = if ($res -eq 'nota') { $antes } else { $res }
    $det = if ($res -eq 'nota') { "Nota: $Nota" } else { $Nota }
    Anadir-Registro $rutaReg @((Nueva-Entrada (Get-Date).ToString($script:FormatoFecha) $Regla ([string]$x.Carga.Reglas[$Regla].Version) $antes $ahora $ev.Huella $det 'usuario'))
    $r = Accion-Analizar -SinTexto
    return [ordered]@{
        ok = $true; accion = 'marcar'
        texto = "$Regla marcada como $ahora en $($r.P.Nombre). Vale mientras la evidencia no cambie; queda en el registro con tu motivo."
        contexto = $null
    }
}

function Accion-Buscar {
    $carga = Cargar-Reglas $script:CarpetaMod '' $script:VersionMotor
    $alias = Leer-Alias $Datos
    return [ordered]@{ ok = $true; accion = 'buscar'; texto = (Texto-Busqueda $carga.Reglas $Texto $alias) }
}

function Accion-Reglas {
    $carga = Cargar-Reglas $script:CarpetaMod '' $script:VersionMotor
    $lista = @($carga.Reglas.Values | ForEach-Object { [ordered]@{ id = $_.Id; titulo = $_.Titulo; nivel = $_.Nivel; estado = $_.Estado; version = $_.Version; comprobaciones = $_.Comprobaciones.Count; verificadaEn = @($_.VerificadaEn); origen = @($_.Origen) } })
    $txt = "$($lista.Count) reglas; $($carga.Errores.Count) con errores." + $(if ($carga.Errores.Count -gt 0) { "`n" + ($carga.Errores -join "`n") } else { '' })
    return [ordered]@{ ok = ($carga.Errores.Count -eq 0); accion = 'reglas'; texto = $txt; reglas = $lista; errores = @($carga.Errores) }
}

try {
    switch ($Accion) {
        'analizar' { $r = Accion-Analizar; if ($Crudo) { $salida = $r } else { $salida = $r.Salida } }
        'estado' { $salida = Accion-Estado }
        'informe' { $salida = Accion-Informe }
        'marcar' { $salida = Accion-Marcar }
        'buscar' { $salida = Accion-Buscar }
        'reglas' { $salida = Accion-Reglas }
    }
    Emitir $salida
    exit 0
}
catch {
    $msg = Ocultar-Secretos $_.Exception.Message
    $donde = ''
    if ($_.InvocationInfo -and $_.InvocationInfo.ScriptName) { $donde = " ($([System.IO.Path]::GetFileName($_.InvocationInfo.ScriptName)):$($_.InvocationInfo.ScriptLineNumber))" }
    Emitir ([ordered]@{ ok = $false; accion = $Accion; error = "$msg$donde" })
    exit 1
}
