# Lectura de las reglas: un fichero .md por regla, con cabecera YAML (subconjunto) y cuerpo.
#
# YAML admitido (sangría de 2 espacios, sin tabuladores):
#   clave: valor                 escalar (comillas simples para expresiones regulares)
#   clave: [a, 'b', "c"]         lista en una línea
#   clave:                       lista en bloque de escalares o de mapas
#     - id: x
#       tipo: patron
#       buscar:
#         - 'regex'
# Las claves valen con o sin tildes (título = titulo). Un escalar sin comillas admite
# un comentario final « # ...».

$script:EstadosRegla = @('borrador', 'verificada', 'en revision', 'retirada')
$script:NivelesRegla = @('O', 'C', 'R', 'off')
$script:TiposComprobacion = @('patron', 'ficheros', 'config', 'especial')
$script:ReIdRegla = '^[A-Z]{2,5}-\d{5}$'

function Leer-Escalar {
    param([string]$Valor)
    $v = $Valor.Trim()
    if ($v.Length -ge 2 -and $v[0] -eq "'" -and $v[$v.Length - 1] -eq "'") {
        return $v.Substring(1, $v.Length - 2).Replace("''", "'")
    }
    if ($v.Length -ge 2 -and $v[0] -eq '"' -and $v[$v.Length - 1] -eq '"') {
        $s = $v.Substring(1, $v.Length - 2)
        $s = $s.Replace('\\', [string][char]1).Replace('\"', '"').Replace('\n', "`n").Replace('\t', "`t").Replace([string][char]1, '\')
        return $s
    }
    return ($v -replace '\s+#.*$', '').Trim()
}

function Leer-ListaEnLinea {
    param([string]$Valor)
    $t = $Valor.Trim()
    $interior = $t.Substring(1, $t.Length - 2)
    $partes = [System.Collections.Generic.List[string]]::new()
    $buf = New-Object System.Text.StringBuilder
    $comilla = [char]0
    for ($i = 0; $i -lt $interior.Length; $i++) {
        $ch = $interior[$i]
        if ($comilla -ne [char]0) {
            [void]$buf.Append($ch)
            if ($ch -eq $comilla) {
                if ($comilla -eq "'" -and $i + 1 -lt $interior.Length -and $interior[$i + 1] -eq "'") { [void]$buf.Append("'"); $i++; continue }
                $comilla = [char]0
            }
            continue
        }
        if ($ch -eq "'" -or $ch -eq '"') { $comilla = $ch; [void]$buf.Append($ch); continue }
        if ($ch -eq ',') { $partes.Add($buf.ToString()); [void]$buf.Clear(); continue }
        [void]$buf.Append($ch)
    }
    if ($buf.ToString().Trim() -ne '') { $partes.Add($buf.ToString()) }
    $res = [System.Collections.Generic.List[object]]::new()
    foreach ($p in $partes) { $e = Leer-Escalar $p; if ($e -ne '') { $res.Add($e) } }
    return , $res.ToArray()
}

function Leer-ValorYaml {
    param([string]$Valor)
    if ($Valor.TrimStart().StartsWith('[')) {
        if (-not $Valor.TrimEnd().EndsWith(']')) { throw "lista sin cerrar: $Valor" }
        return , (Leer-ListaEnLinea $Valor)
    }
    return (Leer-Escalar $Valor)
}

function Yaml-Mapa {
    param([int]$Sangria)
    $m = [ordered]@{}
    while ($script:YamlPos -lt $script:YamlTok.Count) {
        $t = $script:YamlTok[$script:YamlPos]
        if ($t.I -lt $Sangria) { break }
        if ($t.I -gt $Sangria) { throw "sangría inesperada en «$($t.T)»" }
        if ($t.T -eq '-' -or $t.T.StartsWith('- ')) { break }
        if ($t.T -notmatch '^([^:''"\[\]]+?):(?:\s+(.*))?$') { throw "línea no válida: «$($t.T)»" }
        $clave = Normalizar $Matches[1].Trim()
        $valor = $Matches[2]
        if ($m.Contains($clave)) { throw "clave repetida: $clave" }
        $script:YamlPos++
        if ($null -eq $valor -or $valor.Trim() -eq '') {
            $sig = $null
            if ($script:YamlPos -lt $script:YamlTok.Count) { $sig = $script:YamlTok[$script:YamlPos] }
            if ($null -ne $sig -and ($sig.T -eq '-' -or $sig.T.StartsWith('- ')) -and $sig.I -ge $Sangria) {
                $m[$clave] = Yaml-Lista $sig.I
            }
            elseif ($null -ne $sig -and $sig.I -gt $Sangria) {
                $m[$clave] = Yaml-Mapa $sig.I
            }
            else { $m[$clave] = '' }
        }
        else {
            $m[$clave] = Leer-ValorYaml $valor
        }
    }
    return $m
}

function Yaml-Lista {
    param([int]$Sangria)
    $lista = [System.Collections.Generic.List[object]]::new()
    while ($script:YamlPos -lt $script:YamlTok.Count) {
        $t = $script:YamlTok[$script:YamlPos]
        if ($t.I -ne $Sangria -or -not ($t.T -eq '-' -or $t.T.StartsWith('- '))) { break }
        $resto = $t.T.Substring(1).Trim()
        if ($resto -match '^([^:''"\[\]]+?):(?:\s+(.*))?$') {
            $script:YamlTok[$script:YamlPos] = @{ I = $Sangria + 2; T = $resto }
            $lista.Add((Yaml-Mapa ($Sangria + 2)))
        }
        else {
            $script:YamlPos++
            $lista.Add((Leer-ValorYaml $resto))
        }
    }
    return , $lista.ToArray()
}

function Leer-Yaml {
    param([string[]]$Lineas)
    $tok = [System.Collections.Generic.List[object]]::new()
    foreach ($l in $Lineas) {
        if ($l -match '^\s*$' -or $l -match '^\s*#') { continue }
        if ($l -match '^\s*\t') { throw "tabulador en la sangría: «$($l.Trim())»" }
        $sang = $l.Length - $l.TrimStart(' ').Length
        $tok.Add(@{ I = $sang; T = $l.Trim() })
    }
    $script:YamlTok = $tok
    $script:YamlPos = 0
    $m = Yaml-Mapa 0
    if ($script:YamlPos -lt $script:YamlTok.Count) { throw "no se pudo leer «$($script:YamlTok[$script:YamlPos].T)»" }
    return $m
}

# Valor de un mapa de la cabecera como lista (admite escalar o lista). Sale por la tubería
# elemento a elemento: quien la recibe la envuelve siempre en @().
function Lista-De {
    param($Mapa, [string]$Clave)
    if ($null -eq $Mapa -or -not $Mapa.Contains($Clave)) { return }
    $v = $Mapa[$Clave]
    if ($null -eq $v -or ($v -is [string] -and $v -eq '')) { return }
    if ($v -is [string]) { return $v }
    foreach ($x in $v) { $x }
}

function Valor-De {
    param($Mapa, [string]$Clave, [string]$PorDefecto = '')
    if ($null -eq $Mapa -or -not $Mapa.Contains($Clave)) { return $PorDefecto }
    $v = $Mapa[$Clave]
    if ($null -eq $v) { return $PorDefecto }
    if ($v -is [string]) { return $v }
    return (@($v) -join ', ')
}

# Lee y valida una regla. Devuelve un hashtable o lanza un error con la causa.
function Leer-Regla {
    param([string]$Ruta)
    $id = [System.IO.Path]::GetFileNameWithoutExtension($Ruta)
    if ($id -notmatch $script:ReIdRegla) { throw "$Ruta : el nombre debe ser el identificador (p. ej. SEG-00001.md)" }
    $texto = Leer-Texto $Ruta
    if ($null -eq $texto) { throw "$id : no se puede leer" }
    $lineas = $texto -split "\r?\n"
    $ini = -1; $fin = -1
    for ($i = 0; $i -lt $lineas.Count; $i++) {
        if ($lineas[$i].Trim() -eq '---') { if ($ini -lt 0) { $ini = $i } elseif ($fin -lt 0) { $fin = $i; break } }
        elseif ($ini -lt 0 -and $lineas[$i].Trim() -ne '') { break }
    }
    if ($ini -lt 0 -or $fin -lt 0) { throw "$id : falta la cabecera entre líneas ---" }
    try { $cab = Leer-Yaml ($lineas[($ini + 1)..($fin - 1)]) }
    catch { throw "$id : cabecera: $($_.Exception.Message)" }

    # Cuerpo: apartados «## Título»
    $secciones = [ordered]@{}
    $actual = $null
    $buf = [System.Collections.Generic.List[string]]::new()
    for ($i = $fin + 1; $i -lt $lineas.Count; $i++) {
        $l = $lineas[$i]
        if ($l -match '^##\s+(.+?)\s*$') {
            if ($null -ne $actual) { $secciones[$actual] = (($buf -join "`n").Trim()) }
            $actual = Normalizar $Matches[1]
            $buf.Clear()
        }
        elseif ($null -ne $actual) { $buf.Add($l) }
    }
    if ($null -ne $actual) { $secciones[$actual] = (($buf -join "`n").Trim()) }

    $nivel = Valor-De $cab 'nivel'
    if ($nivel -notin $script:NivelesRegla) { throw "$id : nivel «$nivel» no válido (O, C, R u off)" }
    $esAnulacion = ($nivel -eq 'off' -and -not $cab.Contains('comprobaciones'))
    $estado = Normalizar (Valor-De $cab 'estado' 'borrador')
    if (-not $esAnulacion) {
        if (-not (Valor-De $cab 'titulo')) { throw "$id : falta el título" }
        if ($estado -notin $script:EstadosRegla) { throw "$id : estado «$estado» no válido" }
        if ((Valor-De $cab 'version') -notmatch '^\d+$') { throw "$id : falta la versión (número entero)" }
    }
    $comprobaciones = [System.Collections.Generic.List[object]]::new()
    $ids = @{}
    foreach ($c in @(Lista-De $cab 'comprobaciones')) {
        if (-not ($c -is [System.Collections.IDictionary])) { throw "$id : cada comprobación debe ser un mapa (id, tipo...)" }
        $cid = Valor-De $c 'id'
        $tipo = Valor-De $c 'tipo'
        if (-not $cid) { throw "$id : una comprobación no tiene id" }
        if ($ids.ContainsKey($cid)) { throw "$id : comprobación repetida: $cid" }
        $ids[$cid] = $true
        if ($tipo -notin $script:TiposComprobacion) { throw "$id/$cid : tipo «$tipo» no válido ($($script:TiposComprobacion -join ', '))" }
        if ($tipo -eq 'especial' -and -not (Valor-De $c 'funcion')) { throw "$id/$cid : falta «función»" }
        if ($tipo -eq 'patron' -and @(Lista-De $c 'buscar').Count -eq 0) { throw "$id/$cid : falta «buscar»" }
        # Las expresiones regulares tienen que compilar
        foreach ($k in 'buscar', 'y', 'no', 'si_fichero', 'no_si_fichero', 'rutas') {
            foreach ($p in @(Lista-De $c $k)) {
                try { [void](Nuevo-Regex ([string]$p)) } catch { throw "$id/$cid : expresión «$k» no válida: $p" }
            }
        }
        $comprobaciones.Add($c)
    }
    if (-not $esAnulacion -and $comprobaciones.Count -eq 0 -and $estado -ne 'retirada') { throw "$id : no tiene comprobaciones" }

    return @{
        Id             = $id
        Ruta           = $Ruta
        Cabecera       = $cab
        Secciones      = $secciones
        Titulo         = Valor-De $cab 'titulo'
        Nivel          = $nivel
        Estado         = $estado
        Version        = Valor-De $cab 'version' '0'
        Ambito         = @(Lista-De $cab 'ambito')
        Aplica         = @(Lista-De $cab 'aplica')
        Origen         = @(Lista-De $cab 'origen')
        VerificadaEn   = @(Lista-De $cab 'verificada_en')
        MotorMinimo    = Valor-De $cab 'motor_minimo' '0.0.0'
        Comprobaciones = $comprobaciones.ToArray()
        EsAnulacion    = $esAnulacion
    }
}

function Comparar-Version {
    param([string]$A, [string]$B)
    $pa = @($A.Split('.') | ForEach-Object { [int]($_ -replace '\D', '0') })
    $pb = @($B.Split('.') | ForEach-Object { [int]($_ -replace '\D', '0') })
    for ($i = 0; $i -lt 3; $i++) {
        $x = 0; $y = 0
        if ($i -lt $pa.Count) { $x = $pa[$i] }
        if ($i -lt $pb.Count) { $y = $pb[$i] }
        if ($x -ne $y) { return [Math]::Sign($x - $y) }
    }
    return 0
}

# Reglas del mod más las del proyecto (.seguridad/reglas). Una regla del proyecto con el mismo
# identificador y «nivel: off» desactiva la del mod. Devuelve @{ Reglas; Errores; Desactivadas }.
function Cargar-Reglas {
    param([string]$CarpetaMod, [string]$CarpetaProyecto, [string]$VersionMotor)
    $reglas = [ordered]@{}
    $errores = [System.Collections.Generic.List[string]]::new()
    $desactivadas = [System.Collections.Generic.List[string]]::new()
    $origenes = @()
    if ($CarpetaMod -and [System.IO.Directory]::Exists($CarpetaMod)) { $origenes += , @($CarpetaMod, 'mod') }
    if ($CarpetaProyecto -and [System.IO.Directory]::Exists($CarpetaProyecto)) { $origenes += , @($CarpetaProyecto, 'proyecto') }
    foreach ($o in $origenes) {
        $ficheros = [System.IO.Directory]::GetFiles($o[0], '*.md', [System.IO.SearchOption]::AllDirectories) | Sort-Object
        foreach ($f in $ficheros) {
            $nombre = [System.IO.Path]::GetFileNameWithoutExtension($f)
            if ($nombre -notmatch $script:ReIdRegla) { continue }
            try { $r = Leer-Regla $f } catch { $errores.Add($_.Exception.Message); continue }
            $r.Procedencia = $o[1]
            if ($r.EsAnulacion) {
                if ($o[1] -eq 'proyecto' -and $reglas.Contains($r.Id)) { $reglas.Remove($r.Id); $desactivadas.Add($r.Id) }
                continue
            }
            if ($reglas.Contains($r.Id)) {
                if ($o[1] -eq 'mod') { $errores.Add("$($r.Id) : identificador repetido en el mod ($f)"); continue }
                $errores.Add("$($r.Id) : el proyecto no puede redefinir una regla del mod (solo «nivel: off»)"); continue
            }
            if ((Comparar-Version $VersionMotor $r.MotorMinimo) -lt 0) {
                $errores.Add("$($r.Id) : necesita el motor $($r.MotorMinimo) o posterior (este es $VersionMotor)"); continue
            }
            $reglas[$r.Id] = $r
        }
    }
    return @{ Reglas = $reglas; Errores = $errores.ToArray(); Desactivadas = $desactivadas.ToArray() }
}
