# Registro de un proyecto: .seguridad/registro.tsv. Fuente única de lo que ha pasado; solo se
# añaden líneas. El estado actual de cada regla es su última línea.
#
# Columnas: fecha · regla · versión · antes · ahora · huella · detalle · quién
#   regla «*»: una línea por análisis.
#   quién «usuario»: marca de /seg-codigo marcar; vale mientras la huella de la evidencia no cambie.

$script:CabeceraRegistro = "fecha`tregla`tversión`tantes`tahora`thuella`tdetalle`tquién"
$script:DiasCaducidad = 180
$script:FormatoFecha = 'yyyy-MM-dd HH:mm'

function Leer-Registro {
    param([string]$Ruta)
    $res = [System.Collections.Generic.List[object]]::new()
    if (-not [System.IO.File]::Exists($Ruta)) { return , $res }
    $t = Leer-Texto $Ruta
    if ($null -eq $t) { return , $res }
    $primera = $true
    foreach ($l in ($t -split "\r?\n")) {
        if ($primera) { $primera = $false; if ($l -match '^fecha\t') { continue } }
        if ($l.Trim() -eq '') { continue }
        $c = $l.Split("`t")
        while ($c.Count -lt 8) { $c += '' }
        $res.Add(@{ Fecha = $c[0]; Regla = $c[1]; Version = $c[2]; Antes = $c[3]; Ahora = $c[4]; Huella = $c[5]; Detalle = $c[6]; Quien = $c[7] })
    }
    return , $res
}

function Ultimas-PorRegla {
    param($Registro)
    $u = @{}
    foreach ($e in $Registro) { if ($e.Regla -ne '*') { $u[$e.Regla] = $e } }
    return $u
}

function Anadir-Registro {
    param([string]$Ruta, $Entradas)
    $lista = @($Entradas)
    if ($lista.Count -eq 0) { return }
    $sb = New-Object System.Text.StringBuilder
    if (-not [System.IO.File]::Exists($Ruta)) { [void]$sb.Append($script:CabeceraRegistro).Append("`n") }
    foreach ($e in $lista) {
        $campos = @($e.Fecha, $e.Regla, $e.Version, $e.Antes, $e.Ahora, $e.Huella, (Campo $e.Detalle), $e.Quien) | ForEach-Object { Campo ([string]$_) }
        [void]$sb.Append(($campos -join "`t")).Append("`n")
    }
    Anadir-Texto $Ruta $sb.ToString()
}

function Nueva-Entrada {
    param([string]$Fecha, [string]$Regla, [string]$Version, [string]$Antes, [string]$Ahora, [string]$Huella, [string]$Detalle, [string]$Quien)
    return @{ Fecha = $Fecha; Regla = $Regla; Version = $Version; Antes = $Antes; Ahora = $Ahora; Huella = $Huella; Detalle = $Detalle; Quien = $Quien }
}

function Dias-Desde {
    param([string]$Fecha)
    try {
        $d = [datetime]::ParseExact($Fecha, $script:FormatoFecha, [System.Globalization.CultureInfo]::InvariantCulture)
        return ((Get-Date) - $d).TotalDays
    }
    catch { return 0 }
}

# Resumen de una evaluación para la columna «detalle».
function Resumen-Evaluacion {
    param($E)
    $h = @($E.Hallazgos)
    switch ($E.Estado) {
        'C' {
            $ids = @($E.Regla.Comprobaciones | Where-Object { (Ambito-Comprobacion $_) -eq 'codigo' } | ForEach-Object { Valor-De $_ 'id' })
            return "Cumple: $($ids -join ', ')"
        }
        'N/A' { return "No aplica: $($E.Motivo)" }
        default {
            if ($h.Count -eq 0) { return $E.Estado }
            $p = $h[0]
            $donde = if ($p.Linea -gt 0) { "$($p.Fichero):$($p.Linea)" } else { $p.Fichero }
            $mas = if ($h.Count -gt 1) { " (y $($h.Count - 1) más)" } else { '' }
            $n = if ($E.Truncado) { "$($h.Count) o más hallazgos" } elseif ($h.Count -eq 1) { '1 hallazgo' } else { "$($h.Count) hallazgos" }
            return "${n}: $donde $($p.Mensaje)$mas"
        }
    }
}

# Aplica las marcas del usuario y calcula las líneas nuevas del registro.
# Deja en cada evaluación .Efectivo (resultado tras la marca) y .Marca (nota del usuario, si la hay).
function Calcular-Registro {
    param($Evaluaciones, $Registro, [string]$Fecha, [string]$Commit)
    $ultimas = Ultimas-PorRegla $Registro
    $nuevas = [System.Collections.Generic.List[object]]::new()
    foreach ($e in $Evaluaciones) {
        $id = $e.Regla.Id
        $ver = [string]$e.Regla.Version
        $u = $null
        if ($ultimas.ContainsKey($id)) { $u = $ultimas[$id] }
        $e.Efectivo = $e.Estado
        $e.Marca = ''
        if ($null -ne $u -and $u.Quien -eq 'usuario' -and $u.Huella -eq $e.Huella -and $u.Ahora -in @('C', 'NC', 'P', 'N/A')) {
            $e.Efectivo = $u.Ahora
            $e.Marca = $u.Detalle
            continue
        }
        if ($null -eq $u) {
            $nuevas.Add((Nueva-Entrada $Fecha $id $ver '-' $e.Efectivo $e.Huella (Resumen-Evaluacion $e) 'análisis'))
        }
        elseif ($u.Ahora -ne $e.Efectivo) {
            $det = Resumen-Evaluacion $e
            if ($e.Efectivo -eq 'C' -and ($u.Ahora -eq 'NC' -or $u.Ahora -eq 'P')) {
                $det = "Ya no se detecta lo de antes: $($u.Detalle)"
                if ($Commit) { $det = "$det · commit $Commit" }
            }
            $nuevas.Add((Nueva-Entrada $Fecha $id $ver $u.Ahora $e.Efectivo $e.Huella $det 'análisis'))
        }
        elseif ($u.Version -ne $ver) {
            $nuevas.Add((Nueva-Entrada $Fecha $id $ver $u.Ahora $e.Efectivo $e.Huella "Regla actualizada a la versión $ver" 'análisis'))
        }
        elseif ((Dias-Desde $u.Fecha) -ge $script:DiasCaducidad) {
            $nuevas.Add((Nueva-Entrada $Fecha $id $ver $u.Ahora $e.Efectivo $e.Huella 'Revalidado' 'análisis'))
        }
    }
    return , $nuevas
}

# Historial de lo resuelto: reglas que pasaron de NC (o P) a C, con su primer hallazgo y la corrección.
function Historial-Resueltos {
    param($Registro)
    $porRegla = [ordered]@{}
    foreach ($e in $Registro) {
        if ($e.Regla -eq '*') { continue }
        if (-not $porRegla.Contains($e.Regla)) { $porRegla[$e.Regla] = [System.Collections.Generic.List[object]]::new() }
        $porRegla[$e.Regla].Add($e)
    }
    $res = [System.Collections.Generic.List[object]]::new()
    foreach ($id in $porRegla.Keys) {
        $primeraNc = $null
        $notas = [System.Collections.Generic.List[string]]::new()
        foreach ($e in $porRegla[$id]) {
            if ($e.Ahora -eq 'NC' -and $null -eq $primeraNc) { $primeraNc = $e }
            if ($e.Quien -eq 'usuario') { $notas.Add("$($e.Fecha): $($e.Detalle)") }
            if ($e.Ahora -eq 'C' -and $null -ne $primeraNc -and ($e.Antes -eq 'NC' -or $e.Antes -eq 'P')) {
                $res.Add(@{ Regla = $id; Detectado = $primeraNc; Resuelto = $e; Notas = $notas.ToArray() })
                $primeraNc = $null
                $notas = [System.Collections.Generic.List[string]]::new()
            }
        }
    }
    return , $res
}
