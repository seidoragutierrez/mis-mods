<#
  Pruebas del motor de /seg-codigo (motor/seg.ps1).
    pwsh -NoProfile -File plugins/seguridad/tests/motor.tests.ps1
    powershell -NoProfile -ExecutionPolicy RemoteSigned -File plugins\seguridad\tests\motor.tests.ps1
  Lanza el motor con el mismo PowerShell que ejecuta las pruebas. Sale con 1 si algo falla.

  Casos: tests/reglas/<regla>/{no-cumple,cumple}/, inventados. El fichero .seguridad-caso de
  cada caso lista los hallazgos esperados: «- <comprobación> ~ <expresión>», donde la expresión
  se busca en «fichero:línea mensaje».
#>
param([string]$Exe = '')

$ErrorActionPreference = 'Stop'
$mod = Split-Path $PSScriptRoot -Parent
$seg = Join-Path (Join-Path $mod 'motor') 'seg.ps1'
if (-not $Exe) { $Exe = (Get-Process -Id $PID).Path }
$esWindows = [System.Environment]::OSVersion.Platform -eq [System.PlatformID]::Win32NT
$script:Fallos = [System.Collections.Generic.List[string]]::new()
$script:Pruebas = 0
$utf8 = New-Object System.Text.UTF8Encoding($false)

function Comprobar {
    param([string]$Nombre, $Ok, [string]$Detalle = '')
    $Ok = [bool]($Ok -and @($Ok).Count -eq 1 -and $Ok -isnot [array])
    $script:Pruebas++
    if ($Ok) { Write-Host "  [ok] $Nombre" }
    else { Write-Host "  [FALLO] $Nombre $Detalle"; $script:Fallos.Add("$Nombre $Detalle") }
}

# Ejecuta el motor con -Json. Devuelve @{ Json; Texto; Codigo }.
function Motor {
    param([string[]]$Argumentos)
    $base = @('-NoProfile', '-NonInteractive')
    if ($esWindows) { $base += @('-ExecutionPolicy', 'RemoteSigned') }
    $salida = & $Exe @base -File $seg @Argumentos -Json 2>&1
    $codigo = $LASTEXITCODE
    $texto = (@($salida) | ForEach-Object { "$_" }) -join "`n"
    $json = $null
    try { $json = $texto | ConvertFrom-Json } catch { $json = $null }
    return @{ Json = $json; Texto = $texto; Codigo = $codigo }
}

function Esperados {
    param([string]$Caso)
    $f = Join-Path $Caso '.seguridad-caso'
    $res = @()
    foreach ($l in [System.IO.File]::ReadAllLines($f, $utf8)) {
        if ($l -match '^\s*-\s*([\w\-]+)\s*(?:~\s*(.+?))?\s*$') { $res += , @($Matches[1], $Matches[2]) }
    }
    return , $res
}

function Copiar-Caso {
    param([string]$Origen, [string]$Destino)
    if (Test-Path -LiteralPath $Destino) { Remove-Item -LiteralPath $Destino -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $Destino | Out-Null
    Copy-Item -Path (Join-Path $Origen '*') -Destination $Destino -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $Origen '.seguridad-caso') -Destination $Destino -Force
}

function Lineas-Registro {
    param([string]$Proyecto)
    $r = Join-Path (Join-Path $Proyecto '.seguridad') 'registro.tsv'
    if (-not (Test-Path -LiteralPath $r)) { return }
    [System.IO.File]::ReadAllLines($r, $utf8) | Select-Object -Skip 1
}

Write-Host "Motor: $seg"
Write-Host "PowerShell: $($PSVersionTable.PSVersion) ($Exe)"

# --- 1. Las reglas se leen sin errores ------------------------------------------------------------
Write-Host "`nReglas"
$r = Motor @('-Accion', 'reglas')
Comprobar 'el motor responde en JSON' ($null -ne $r.Json) $r.Texto
if ($null -ne $r.Json) {
    Comprobar 'todas las reglas se leen sin errores' ($r.Json.ok -eq $true) (($r.Json.errores) -join ' | ')
    $ids = @($r.Json.reglas | ForEach-Object { $_.id })
    Comprobar 'están las reglas SEG-00001 a SEG-00007' ((@('SEG-00001', 'SEG-00002', 'SEG-00003', 'SEG-00004', 'SEG-00005', 'SEG-00006', 'SEG-00007') | Where-Object { $ids -notcontains $_ }).Count -eq 0) ($ids -join ', ')
}

# --- 2. Cada regla en los dos sentidos ------------------------------------------------------------
Write-Host "`nCasos de las reglas"
$casos = Join-Path $PSScriptRoot 'reglas'
foreach ($dir in (Get-ChildItem -LiteralPath $casos -Directory | Sort-Object Name)) {
    $id = $dir.Name
    foreach ($sentido in 'no-cumple', 'cumple') {
        $caso = Join-Path $dir.FullName $sentido
        if (-not (Test-Path -LiteralPath $caso)) { Comprobar "${id}/${sentido} existe" $false; continue }
        $r = Motor @('-Accion', 'analizar', '-Ruta', $caso, '-Crudo', '-SinGit', '-SoloRegla', $id)
        if ($null -eq $r.Json -or -not $r.Json.ok) { Comprobar "${id}/${sentido}: el motor responde" $false $r.Texto; continue }
        $ev = @($r.Json.reglas | Where-Object { $_.id -eq $id }) | Select-Object -First 1
        if ($null -eq $ev) { Comprobar "${id}/${sentido}: la regla se evalúa" $false; continue }
        $hall = @($ev.hallazgos)
        $resumen = ($hall | ForEach-Object { "$($_.comprobacion) $($_.fichero):$($_.linea) $($_.mensaje)" }) -join ' | '
        $dudosos = @($hall | Where-Object { $_.estado -eq '?' })
        Comprobar "${id}/${sentido}: sin errores de comprobación" ($dudosos.Count -eq 0) $resumen
        if ($sentido -eq 'cumple') {
            Comprobar "${id}/cumple: cumple sin hallazgos" ($ev.estado -eq 'C' -and $hall.Count -eq 0) "estado=$($ev.estado) $resumen"
            continue
        }
        Comprobar "${id}/no-cumple: no cumple" ($ev.estado -eq 'NC') "estado=$($ev.estado) $resumen"
        foreach ($e in (Esperados $caso)) {
            $comp = $e[0]; $re = $e[1]
            $ok = @($hall | Where-Object { $_.comprobacion -eq $comp -and (-not $re -or "$($_.fichero):$($_.linea) $($_.mensaje)" -match $re) }).Count -gt 0
            $txt = if ($re) { "$comp ~ $re" } else { $comp }
            Comprobar "${id}/no-cumple: detecta $txt" $ok $resumen
        }
    }
}

# --- 3. Las carpetas de casos no se analizan desde fuera ----------------------------------------
Write-Host "`nExclusión de los casos de prueba"
$r = Motor @('-Accion', 'analizar', '-Ruta', $casos, '-Crudo', '-SinGit')
$conHallazgos = @($r.Json.reglas | Where-Object { @($_.hallazgos).Count -gt 0 })
Comprobar 'analizar la carpeta de casos no mira dentro de ellos' ($r.Json.ok -and $conHallazgos.Count -eq 0) (($conHallazgos | ForEach-Object { $_.id }) -join ', ')

# --- 4. Registro, marcas, informes y secretos ----------------------------------------------------
Write-Host "`nRegistro, marcas e informes"
$tmp = Join-Path ([System.IO.Path]::GetTempPath()) ("seg-pruebas-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
$proy = Join-Path $tmp 'proyecto'
$datos = Join-Path $tmp 'datos'
New-Item -ItemType Directory -Force -Path $datos | Out-Null
[System.IO.File]::WriteAllText((Join-Path $datos 'alias.tsv'), "# alias`tnombre real`nORG1`tNorma de prueba`n", $utf8)
$salidas = [System.Collections.Generic.List[string]]::new()
try {
    Copiar-Caso (Join-Path $casos 'SEG-00004/no-cumple') $proy

    $r = Motor @('-Accion', 'analizar', '-Ruta', $proy, '-SinGit', '-Datos', $datos)
    $salidas.Add($r.Texto)
    Comprobar 'analizar responde' ($r.Json.ok -eq $true) $r.Texto
    Comprobar 'el resumen nombra la regla que no cumple' ("$($r.Json.texto)" -match 'SEG-00004') "$($r.Json.texto)"
    Comprobar 'la nota para el modelo es corta y apunta a por-resolver.md' ("$($r.Json.contexto)" -match 'por-resolver\.md' -and "$($r.Json.contexto)".Length -lt 600) "$($r.Json.contexto)"
    $l1 = @(Lineas-Registro $proy)
    Comprobar 'el primer análisis escribe el registro' ($l1.Count -ge 2 -and @($l1 | Where-Object { $_ -match "^[^\t]+\tSEG-00004\t1\t-\tNC\t" }).Count -eq 1) ($l1 -join ' / ')
    Comprobar 'por-resolver.md existe' (Test-Path -LiteralPath (Join-Path $proy '.seguridad/por-resolver.md'))

    $r = Motor @('-Accion', 'analizar', '-Ruta', $proy, '-SinGit')
    $salidas.Add($r.Texto)
    $l2 = @(Lineas-Registro $proy)
    Comprobar 'sin cambios, el registro solo añade la línea del análisis' ($l2.Count -eq $l1.Count + 1 -and $l2[-1] -match "^[^\t]+\t\*\t") ($l2 -join ' / ')

    $r = Motor @('-Accion', 'marcar', '-Ruta', $proy, '-SinGit', '-Regla', 'SEG-00004', '-Resultado', 'N/A', '-Nota', 'prueba de marca')
    $salidas.Add($r.Texto)
    Comprobar 'marcar responde' ($r.Json.ok -eq $true) $r.Texto
    $l3 = @(Lineas-Registro $proy)
    $marca = @($l3 | Where-Object { $_ -match "\tSEG-00004\t" }) | Select-Object -Last 1
    Comprobar 'la marca queda en el registro con su motivo y quién' ($marca -match "\tNC\tN/A\t[0-9a-f]{8}\tprueba de marca\tusuario$") $marca
    $r = Motor @('-Accion', 'analizar', '-Ruta', $proy, '-SinGit')
    $salidas.Add($r.Texto)
    Comprobar 'con la misma evidencia se respeta la marca' ($r.Json.estados.'SEG-00004' -eq 'N/A') ($r.Json.estados | ConvertTo-Json -Compress)

    Remove-Item -LiteralPath (Join-Path $proy 'certificado.pfx') -Force
    $r = Motor @('-Accion', 'analizar', '-Ruta', $proy, '-SinGit')
    $salidas.Add($r.Texto)
    $ult = @(Lineas-Registro $proy | Where-Object { $_ -match "\tSEG-00004\t" }) | Select-Object -Last 1
    Comprobar 'si la evidencia cambia, la marca deja de valer' ($r.Json.estados.'SEG-00004' -eq 'NC' -and $ult -match "\tN/A\tNC\t") $ult

    # Corregido: se copian los ficheros del caso que cumple
    foreach ($f in 'Datos', 'Claves.ejemplo.config', 'Empresas.ejemplo.xml') { Remove-Item -LiteralPath (Join-Path $proy $f) -Recurse -Force }
    Copy-Item -Path (Join-Path $casos 'SEG-00004/cumple/*') -Destination $proy -Recurse -Force
    $r = Motor @('-Accion', 'analizar', '-Ruta', $proy, '-SinGit')
    $salidas.Add($r.Texto)
    $ult = @(Lineas-Registro $proy | Where-Object { $_ -match "\tSEG-00004\t" }) | Select-Object -Last 1
    Comprobar 'al corregirlo, el registro anota que ya no se detecta' ($ult -match "\tNC\tC\t[0-9a-f]*\tYa no se detecta") $ult
    Comprobar 'sin verificar en esa tecnología no da «cumple»: sale sin verificar' ($r.Json.estados.'SEG-00004' -eq 'SV') ($r.Json.estados | ConvertTo-Json -Compress)
    Comprobar 'una regla en borrador tampoco da «cumple»' ($r.Json.estados.'SEG-00003' -eq 'SV') ($r.Json.estados | ConvertTo-Json -Compress)

    $r = Motor @('-Accion', 'informe', '-Ruta', $proy, '-SinGit', '-Datos', $datos)
    $salidas.Add($r.Texto)
    $inf = Join-Path $proy ".seguridad/informes/$((Get-Date).ToString('yyyy-MM-dd')).md"
    Comprobar 'el informe completo se escribe' ($r.Json.ok -and (Test-Path -LiteralPath $inf)) $r.Texto
    if (Test-Path -LiteralPath $inf) {
        $ti = [System.IO.File]::ReadAllText($inf, $utf8)
        $salidas.Add($ti)
        Comprobar 'el informe trae el historial de lo resuelto' ($ti -match '## Historial de lo resuelto' -and $ti -match '\| SEG-00004 \|') ''
        Comprobar 'el informe usa el nombre real de la norma (alias local)' ($ti -match 'Norma de prueba WEB-0\d' -and $ti -notmatch 'ORG1') ''
    }
    $r = Motor @('-Accion', 'informe', '-Ruta', $proy, '-SinGit', '-Datos', $datos, '-Filtro', 'Norma de prueba')
    $salidas.Add($r.Texto)
    $infN2 = Get-ChildItem -LiteralPath (Join-Path $proy '.seguridad/informes') -Filter '*norma*' | Select-Object -First 1
    Comprobar 'el informe por norma se escribe' ($r.Json.ok -and $null -ne $infN2) $r.Texto
    if ($null -ne $infN2) {
        $tn = [System.IO.File]::ReadAllText($infN2.FullName, $utf8)
        $salidas.Add($tn)
        Comprobar 'el informe por norma lista sus requisitos' ($tn -match '\| WEB-04 \|' -and $tn -match '\| IAM-06 \|') ''
    }

    # Una regla verificada en la tecnología del proyecto sí da «cumple»
    $wf = Join-Path $tmp 'webforms'
    New-Item -ItemType Directory -Force -Path $wf | Out-Null
    [System.IO.File]::WriteAllText((Join-Path $wf 'Web.config'), "<?xml version=`"1.0`"?>`n<configuration><system.web><compilation debug=`"false`" /></system.web></configuration>`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $wf 'Global.asax'), "<%@ Application Language=`"vb`" %>`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $wf 'Default.aspx'), "<%@ Page Language=`"VB`" %>`n", $utf8)
    [System.IO.File]::WriteAllText((Join-Path $wf 'Consultas.vb'), "Public Module Consultas`n    Public Function Sql() As String`n        Return `"SELECT * FROM T WHERE Id = @id`"`n    End Function`nEnd Module`n", $utf8)
    $r = Motor @('-Accion', 'analizar', '-Ruta', $wf, '-SinGit')
    Comprobar 'una regla verificada en esa tecnología da «cumple»' ($r.Json.estados.'SEG-00007' -eq 'C') ($r.Json.estados | ConvertTo-Json -Compress)

    $r = Motor @('-Accion', 'estado', '-Ruta', $proy, '-SinGit')
    $salidas.Add($r.Texto)
    Comprobar 'estado responde sin analizar' ($r.Json.ok -and "$($r.Json.texto)" -match 'último análisis') "$($r.Json.texto)"

    $r = Motor @('-Accion', 'buscar', '-Texto', 'contraseña', '-Datos', $datos)
    Comprobar 'buscar encuentra la regla de secretos' ($r.Json.ok -and "$($r.Json.texto)" -match 'SEG-00004') "$($r.Json.texto)"

    $r = Motor @('-Accion', 'analizar', '-Ruta', (Join-Path $tmp 'no-existe'))
    Comprobar 'una carpeta que no existe da un error claro' ($r.Codigo -ne 0 -and $r.Json.ok -eq $false -and "$($r.Json.error)" -match 'No existe') $r.Texto

    $r = Motor @('-Accion', 'marcar', '-Ruta', $proy, '-SinGit', '-Regla', 'SEG-00004', '-Resultado', 'X', '-Nota', 'n')
    Comprobar 'marcar con un resultado no válido da error' ($r.Json.ok -eq $false) $r.Texto

    # Ningún secreto de los casos sale en la salida ni en los ficheros de .seguridad/
    Copiar-Caso (Join-Path $casos 'SEG-00004/no-cumple') $proy
    $r = Motor @('-Accion', 'informe', '-Ruta', $proy, '-SinGit')
    $salidas.Add($r.Texto)
    $r = Motor @('-Accion', 'analizar', '-Ruta', $proy, '-Crudo', '-SinGit')
    $salidas.Add($r.Texto)
    foreach ($f in (Get-ChildItem -LiteralPath (Join-Path $proy '.seguridad') -Recurse -File)) { $salidas.Add([System.IO.File]::ReadAllText($f.FullName, $utf8)) }
    $fugas = @($salidas | Where-Object { $_ -match 'Prueba-?Falsa' })
    Comprobar 'ningún secreto sale en la salida ni en .seguridad/' ($fugas.Count -eq 0) "($($fugas.Count) salidas con secretos)"
}
finally {
    if (Test-Path -LiteralPath $tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force }
}

Write-Host ""
if ($script:Fallos.Count -gt 0) {
    Write-Host "$($script:Fallos.Count) de $($script:Pruebas) pruebas fallan:"
    $script:Fallos | ForEach-Object { Write-Host "  - $_" }
    exit 1
}
Write-Host "$($script:Pruebas) pruebas correctas."
exit 0
