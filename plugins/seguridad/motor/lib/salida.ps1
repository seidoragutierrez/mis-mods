# Textos y ficheros de salida: resumen para el usuario, nota para el modelo, por-resolver.md e informes.

$script:MaxReglasPorResolver = 20
$script:MaxHallazgosPorRegla = 10
$script:Simbolos = @{ 'NC' = '✘'; 'P' = '◷'; '?' = '?'; 'SV' = '◌'; 'C' = '✔'; 'N/A' = '–' }
$script:Nombres = @{ 'NC' = 'no cumple'; 'P' = 'pendiente'; '?' = 'no se pudo comprobar'; 'SV' = 'sin verificar'; 'C' = 'cumple'; 'N/A' = 'no aplica' }
$script:Plurales = @{ 'NC' = 'no cumplen'; 'P' = 'pendientes'; '?' = 'no se pudieron comprobar'; 'SV' = 'sin verificar'; 'C' = 'cumplen'; 'N/A' = 'no aplican' }
$script:NivelTexto = @{ 'O' = 'obligatoria'; 'C' = 'condicional'; 'R' = 'recomendada' }
$script:OrdenEstado = @{ 'NC' = 0; '?' = 1; 'P' = 2; 'SV' = 3; 'C' = 4; 'N/A' = 5 }
$script:OrdenNivel = @{ 'O' = 0; 'C' = 1; 'R' = 2 }

# Resultado que se enseña: un «cumple» de una regla sin verificar (o de una tecnología en la
# que no está verificada) se enseña como «sin verificar».
function Estado-Mostrado {
    param($E)
    $ef = $E.Efectivo
    if ($ef -ne 'C') { return $ef }
    if ($E.Regla.Estado -ne 'verificada') { return 'SV' }
    foreach ($p in @($E.Pilas)) { if (@($E.Regla.VerificadaEn) -notcontains $p) { return 'SV' } }
    return 'C'
}

function Motivo-SinVerificar {
    param($E)
    if ($E.Regla.Estado -ne 'verificada') { return "regla en estado «$($E.Regla.Estado)»" }
    $faltan = @($E.Pilas | Where-Object { @($E.Regla.VerificadaEn) -notcontains $_ })
    return "sin verificar en $($faltan -join ', ')"
}

function Ordenar-Evaluaciones {
    param($Evaluaciones)
    return , @($Evaluaciones | Sort-Object @{ Expression = { $script:OrdenEstado[(Estado-Mostrado $_)] } }, @{ Expression = { $script:OrdenNivel[$_.Regla.Nivel] } }, @{ Expression = { $_.Regla.Id } })
}

function Contar-Estados {
    param($Evaluaciones)
    $c = [ordered]@{ 'NC' = 0; 'P' = 0; '?' = 0; 'SV' = 0; 'C' = 0; 'N/A' = 0 }
    foreach ($e in $Evaluaciones) { $c[(Estado-Mostrado $e)]++ }
    return $c
}

# «12 hallazgos», o «50 o más» si alguna comprobación llegó al tope.
function Cuantos {
    param($E, [int]$N)
    if ($E.Truncado) { return "$N o más hallazgos" }
    if ($N -eq 1) { return '1 hallazgo' }
    return "$N hallazgos"
}

function Donde {
    param($H)
    if ($H.Linea -gt 0) { return "$($H.Fichero):$($H.Linea)" }
    if ($H.Fichero) { return $H.Fichero }
    return '(proyecto)'
}

function Linea-Recuento {
    param($Cuenta)
    $partes = @()
    foreach ($k in @('NC', 'P', '?', 'SV', 'C', 'N/A')) {
        if ($Cuenta[$k] -gt 0) {
            $txt = if ($Cuenta[$k] -eq 1) { $script:Nombres[$k] } else { $script:Plurales[$k] }
            $partes += "$($script:Simbolos[$k]) $($Cuenta[$k]) $txt"
        }
    }
    if ($partes.Count -eq 0) { return 'Ninguna regla aplicable' }
    return ($partes -join ' · ')
}

# Texto para el usuario (lo enseña /seg-codigo; no va al modelo).
function Texto-Resumen {
    param($P, $Evaluaciones, [string]$Fecha, [string]$RutaPorResolver, [string[]]$Avisos)
    $sb = New-Object System.Text.StringBuilder
    $cuenta = Contar-Estados $Evaluaciones
    [void]$sb.AppendLine("Seguridad del código · $($P.Nombre) · $Fecha · $(@($Evaluaciones).Count) reglas")
    [void]$sb.AppendLine((Linea-Recuento $cuenta))
    $malas = @((Ordenar-Evaluaciones $Evaluaciones) | Where-Object { (Estado-Mostrado $_) -in @('NC', 'P', '?') })
    $n = 0
    foreach ($e in $malas) {
        $n++
        if ($n -gt 10) { [void]$sb.AppendLine("… y $($malas.Count - 10) reglas más en por-resolver.md"); break }
        $est = Estado-Mostrado $e
        $h = @($e.Hallazgos | Where-Object { $_.Estado -eq $est -or $est -eq 'NC' })
        if ($h.Count -eq 0) { $h = @($e.Hallazgos) }
        $marca = if ($e.Regla.Estado -eq 'en revision' -and $est -eq 'NC') { ' (posible falso: regla en revisión)' } else { '' }
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine("$($script:Simbolos[$est]) $($e.Regla.Id) $($e.Regla.Titulo) — $(Cuantos $e $h.Count)$marca")
        foreach ($x in @($h | Select-Object -First 2)) { [void]$sb.AppendLine("   $(Donde $x) $($x.Mensaje)") }
        if ($h.Count -gt 2) { [void]$sb.AppendLine("   … y $($h.Count - 2) más") }
    }
    if ($malas.Count -gt 0) { [void]$sb.AppendLine(''); [void]$sb.AppendLine("Detalle: $RutaPorResolver") }
    foreach ($a in $Avisos) { [void]$sb.AppendLine("⚠ $a") }
    return $sb.ToString().TrimEnd()
}

# Nota para el modelo: mínima. Solo si algo falla; el detalle lo lee del fichero si hace falta.
function Nota-Modelo {
    param($P, $Evaluaciones, [string]$Fecha, [string]$RutaPorResolver)
    $malas = @((Ordenar-Evaluaciones $Evaluaciones) | Where-Object { (Estado-Mostrado $_) -in @('NC', 'P', '?') })
    if ($malas.Count -eq 0) { return $null }
    $ids = @($malas | ForEach-Object { "$($_.Regla.Id) ($(Estado-Mostrado $_))" })
    return "/seg-codigo ($Fecha) en $($P.Raiz): $($ids -join ', '). El detalle, con la evidencia y la corrección de cada regla, está en $RutaPorResolver; léelo solo si el usuario pide revisar o corregir algo de esto."
}

function Primer-Parrafo {
    param([string]$Texto)
    if (-not $Texto) { return '' }
    return (($Texto -split "\n\s*\n")[0] -replace '\s*\n\s*', ' ').Trim()
}

function Origen-Texto {
    param($Regla, $Alias)
    $o = @($Regla.Origen | ForEach-Object { Origen-ConAlias $_ $Alias })
    return ($o -join ', ')
}

function Origen-ConAlias {
    param([string]$Origen, $Alias)
    $partes = $Origen.Trim() -split '\s+', 2
    if ($null -ne $Alias -and $Alias.ContainsKey($partes[0])) {
        if ($partes.Count -gt 1) { return "$($Alias[$partes[0]]) $($partes[1])" }
        return $Alias[$partes[0]]
    }
    return $Origen
}

function Texto-PorResolver {
    param($P, $Evaluaciones, [string]$Fecha, [string]$VersionMotor)
    $sb = New-Object System.Text.StringBuilder
    $cuenta = Contar-Estados $Evaluaciones
    [void]$sb.AppendLine("# Por resolver · $($P.Nombre)")
    [void]$sb.AppendLine('')
    $commit = if ($P.Commit) { " · commit $($P.Commit)" } else { '' }
    [void]$sb.AppendLine("Análisis del $Fecha · $(@($Evaluaciones).Count) reglas$commit · motor $VersionMotor")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine((Linea-Recuento $cuenta))
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('> Se rehace en cada análisis de /seg-codigo: no lo edites. Para un falso positivo o una excepción: `/seg-codigo marcar <regla> <C|NC|P|N/A|nota> "motivo"`.')
    $orden = Ordenar-Evaluaciones $Evaluaciones
    $secciones = @(
        @('NC', 'No cumple'),
        @('?', 'No se pudo comprobar'),
        @('P', 'Pendiente de comprobar')
    )
    $escritas = 0
    foreach ($s in $secciones) {
        $grupo = @($orden | Where-Object { (Estado-Mostrado $_) -eq $s[0] })
        if ($grupo.Count -eq 0) { continue }
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine("## $($s[1])")
        foreach ($e in $grupo) {
            $escritas++
            if ($escritas -gt $script:MaxReglasPorResolver) {
                [void]$sb.AppendLine('')
                [void]$sb.AppendLine("(Hay más reglas: se enseñan las $($script:MaxReglasPorResolver) más importantes. Corrige estas y vuelve a analizar.)")
                break
            }
            $r = $e.Regla
            [void]$sb.AppendLine('')
            $aviso = if ($r.Estado -eq 'en revision' -and $s[0] -eq 'NC') { ' · posible falso: la regla está en revisión' } else { '' }
            [void]$sb.AppendLine("### $($r.Id) · $($r.Titulo) ($($script:NivelTexto[$r.Nivel]))$aviso")
            [void]$sb.AppendLine("Regla: ``$($r.Ruta)``")
            if ($e.Marca) { [void]$sb.AppendLine("Marcada por el usuario: $($e.Marca)") }
            [void]$sb.AppendLine('')
            $h = @($e.Hallazgos)
            foreach ($x in @($h | Select-Object -First $script:MaxHallazgosPorRegla)) {
                $frag = if ($x.Fragmento) { " — ``$($x.Fragmento)``" } else { '' }
                $tag = if ($x.Estado -ne $s[0] -and $x.Estado -ne 'NC') { " [$($script:Nombres[$x.Estado])]" } else { '' }
                [void]$sb.AppendLine("- ``$(Donde $x)`` $($x.Mensaje)$tag$frag")
            }
            if ($h.Count -gt $script:MaxHallazgosPorRegla) { [void]$sb.AppendLine("- … y $($h.Count - $script:MaxHallazgosPorRegla)$(if ($e.Truncado) { ' o más' }) más") }
            $corr = Primer-Parrafo $r.Secciones['que debe conseguir la correccion']
            if ($corr) { [void]$sb.AppendLine(''); [void]$sb.AppendLine("Corrección: $corr") }
        }
        if ($escritas -gt $script:MaxReglasPorResolver) { break }
    }
    $sv = @($orden | Where-Object { (Estado-Mostrado $_) -eq 'SV' })
    if ($sv.Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('## Sin verificar')
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('No se ha detectado nada, pero la regla todavía no está verificada: no cuenta como «cumple».')
        [void]$sb.AppendLine('')
        foreach ($e in $sv) { [void]$sb.AppendLine("- $($e.Regla.Id) · $($e.Regla.Titulo) ($(Motivo-SinVerificar $e))") }
    }
    if ($escritas -eq 0 -and $sv.Count -eq 0) { [void]$sb.AppendLine(''); [void]$sb.AppendLine('Nada por resolver.') }
    return $sb.ToString()
}

# --- Informes -----------------------------------------------------------------------------------
function Seccion-Regla {
    param($Sb, $E, $Alias, [int]$MaxEvidencias = 50)
    $r = $E.Regla
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine("### $($r.Id) · $($r.Titulo)")
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine('| | |')
    [void]$Sb.AppendLine('|---|---|')
    [void]$Sb.AppendLine("| Nivel | $($script:NivelTexto[$r.Nivel]) |")
    if ($r.Origen.Count -gt 0) { [void]$Sb.AppendLine("| Origen | $(Origen-Texto $r $Alias) |") }
    $ver = if ($r.Estado -eq 'verificada' -and $r.VerificadaEn.Count -gt 0) { "verificada ($($r.VerificadaEn -join ', '))" } else { $r.Estado }
    [void]$Sb.AppendLine("| Regla | $ver · versión $($r.Version) |")
    if ($E.Marca) { [void]$Sb.AppendLine("| Marca del usuario | $($E.Marca) |") }
    foreach ($par in @(@('que pasa', 'Qué pasa'), @('riesgo y prioridad', 'Riesgo y prioridad'))) {
        if ($r.Secciones[$par[0]]) { [void]$Sb.AppendLine(''); [void]$Sb.AppendLine("#### $($par[1])"); [void]$Sb.AppendLine(''); [void]$Sb.AppendLine($r.Secciones[$par[0]]) }
    }
    [void]$Sb.AppendLine('')
    [void]$Sb.AppendLine('#### Evidencia')
    [void]$Sb.AppendLine('')
    $h = @($E.Hallazgos)
    foreach ($x in @($h | Select-Object -First $MaxEvidencias)) {
        $frag = if ($x.Fragmento) { " — ``$($x.Fragmento)``" } else { '' }
        $tag = if ($x.Estado -ne 'NC') { " [$($script:Nombres[$x.Estado])]" } else { '' }
        [void]$Sb.AppendLine("- ``$(Donde $x)`` $($x.Mensaje)$tag$frag")
    }
    if ($h.Count -gt $MaxEvidencias) { [void]$Sb.AppendLine("- … y $($h.Count - $MaxEvidencias) más") }
    if ($E.Truncado) { [void]$Sb.AppendLine("- (Hay más: cada comprobación enseña como mucho $($script:MaxHallazgos). Corrige estos y vuelve a analizar.)") }
    foreach ($par in @(@('que debe conseguir la correccion', 'Qué debe conseguir la corrección'), @('como se comprueba', 'Cómo se comprueba'))) {
        if ($r.Secciones[$par[0]]) { [void]$Sb.AppendLine(''); [void]$Sb.AppendLine("#### $($par[1])"); [void]$Sb.AppendLine(''); [void]$Sb.AppendLine($r.Secciones[$par[0]]) }
    }
}

function Gravedad-Mostrada {
    param([string[]]$Estados)
    foreach ($k in @('NC', '?', 'P', 'SV', 'C', 'N/A')) { if ($Estados -contains $k) { return $k } }
    return 'N/A'
}

function Texto-Informe {
    param($P, $Evaluaciones, $Registro, [string]$Fecha, [string]$Filtro, $Alias, [string]$VersionMotor)
    $sb = New-Object System.Text.StringBuilder
    $orden = Ordenar-Evaluaciones $Evaluaciones
    $cuenta = Contar-Estados $Evaluaciones
    $f = Normalizar $Filtro
    $titulo = switch ($f) { 'completo' { 'Informe de seguridad del código' } 'no-cumple' { 'Informe de seguridad del código: lo que no cumple' } 'resueltos' { 'Informe de seguridad del código: lo resuelto' } default { "Informe de seguridad del código por norma: $Filtro" } }
    [void]$sb.AppendLine("# $titulo · $($P.Nombre)")
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('| | |')
    [void]$sb.AppendLine('|---|---|')
    [void]$sb.AppendLine("| Proyecto | ``$($P.Raiz)`` |")
    [void]$sb.AppendLine("| Fecha | $Fecha |")
    if ($P.Commit) { [void]$sb.AppendLine("| Commit | $($P.Commit) |") }
    [void]$sb.AppendLine("| Tecnologías | $($P.Pilas -join ', ') |")
    [void]$sb.AppendLine("| Reglas | $(@($Evaluaciones).Count) · motor $VersionMotor |")
    [void]$sb.AppendLine('| Clasificación | Confidencial: describe debilidades del código |')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('## Resumen')
    [void]$sb.AppendLine('')
    [void]$sb.AppendLine('| Resultado | Reglas |')
    [void]$sb.AppendLine('|---|---|')
    foreach ($k in @('NC', '?', 'P', 'SV', 'C', 'N/A')) { [void]$sb.AppendLine("| $($script:Simbolos[$k]) $($script:Nombres[$k]) | $($cuenta[$k]) |") }

    if ($f -eq 'completo' -or $f -eq 'no-cumple') {
        $nc = @($orden | Where-Object { (Estado-Mostrado $_) -eq 'NC' })
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('## No cumple')
        if ($nc.Count -eq 0) { [void]$sb.AppendLine(''); [void]$sb.AppendLine('Ninguna regla.') }
        foreach ($e in $nc) { Seccion-Regla $sb $e $Alias }
    }
    if ($f -eq 'completo') {
        foreach ($par in @(@('?', 'No se pudo comprobar'), @('P', 'Pendiente de comprobar'))) {
            $g = @($orden | Where-Object { (Estado-Mostrado $_) -eq $par[0] })
            if ($g.Count -eq 0) { continue }
            [void]$sb.AppendLine('')
            [void]$sb.AppendLine("## $($par[1])")
            foreach ($e in $g) { Seccion-Regla $sb $e $Alias }
        }
        $sv = @($orden | Where-Object { (Estado-Mostrado $_) -eq 'SV' })
        if ($sv.Count -gt 0) {
            [void]$sb.AppendLine(''); [void]$sb.AppendLine('## Sin verificar'); [void]$sb.AppendLine('')
            foreach ($e in $sv) { [void]$sb.AppendLine("- $($e.Regla.Id) · $($e.Regla.Titulo) ($(Motivo-SinVerificar $e))") }
        }
        $c = @($orden | Where-Object { (Estado-Mostrado $_) -eq 'C' })
        if ($c.Count -gt 0) {
            [void]$sb.AppendLine(''); [void]$sb.AppendLine('## Cumple'); [void]$sb.AppendLine('')
            foreach ($e in $c) { [void]$sb.AppendLine("- $($e.Regla.Id) · $($e.Regla.Titulo)") }
        }
        $na = @($orden | Where-Object { (Estado-Mostrado $_) -eq 'N/A' })
        if ($na.Count -gt 0) {
            [void]$sb.AppendLine(''); [void]$sb.AppendLine('## No aplica'); [void]$sb.AppendLine('')
            foreach ($e in $na) { [void]$sb.AppendLine("- $($e.Regla.Id) · $($e.Regla.Titulo) ($($e.Motivo))") }
        }
    }
    if ($f -eq 'completo' -or $f -eq 'resueltos') {
        $hist = Historial-Resueltos $Registro
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('## Historial de lo resuelto')
        [void]$sb.AppendLine('')
        if ($hist.Count -eq 0) { [void]$sb.AppendLine('Todavía no se ha resuelto nada que se detectara antes.') }
        else {
            [void]$sb.AppendLine('| Regla | Detectado | Qué se encontró | Resuelto | Cómo |')
            [void]$sb.AppendLine('|---|---|---|---|---|')
            foreach ($x in $hist) {
                $como = $x.Resuelto.Detalle
                if ($x.Notas.Count -gt 0) { $como = "$como · notas: $($x.Notas -join ' / ')" }
                [void]$sb.AppendLine("| $($x.Regla) | $($x.Detectado.Fecha) | $(($x.Detectado.Detalle) -replace '\|', '/') | $($x.Resuelto.Fecha) | $($como -replace '\|', '/') |")
            }
        }
    }
    if ($f -ne 'completo' -and $f -ne 'no-cumple' -and $f -ne 'resueltos') {
        # Por norma: el filtro es el nombre de la norma o su alias (ORG1 ↔ nombre real en alias.tsv)
        $clave = $Filtro
        if ($null -ne $Alias) { foreach ($k in $Alias.Keys) { if ($Alias[$k] -ieq $Filtro) { $clave = $k } } }
        $req = [ordered]@{}
        foreach ($e in $orden) {
            foreach ($o in $e.Regla.Origen) {
                $partes = $o.Trim() -split '\s+', 2
                if ($partes[0] -ine $clave) { continue }
                $cod = if ($partes.Count -gt 1) { $partes[1] } else { '(general)' }
                if (-not $req.Contains($cod)) { $req[$cod] = [System.Collections.Generic.List[object]]::new() }
                $req[$cod].Add($e)
            }
        }
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine("## Requisitos de $Filtro")
        [void]$sb.AppendLine('')
        if ($req.Count -eq 0) { [void]$sb.AppendLine("Ninguna regla indica como origen «$Filtro».") }
        else {
            [void]$sb.AppendLine('| Requisito | Resultado | Reglas |')
            [void]$sb.AppendLine('|---|---|---|')
            foreach ($cod in ($req.Keys | Sort-Object)) {
                $est = Gravedad-Mostrada @($req[$cod] | ForEach-Object { Estado-Mostrado $_ })
                $rs = @($req[$cod] | ForEach-Object { "$($_.Regla.Id) $($script:Simbolos[(Estado-Mostrado $_)])" })
                [void]$sb.AppendLine("| $cod | $($script:Simbolos[$est]) $($script:Nombres[$est]) | $($rs -join ', ') |")
            }
            [void]$sb.AppendLine('')
            [void]$sb.AppendLine('Un requisito toma el peor resultado de sus reglas. Que todas sus reglas cumplan no prueba que se cumpla el requisito entero: solo cubre lo que comprueban las reglas.')
        }
    }
    return $sb.ToString()
}

# --- Búsqueda de reglas -------------------------------------------------------------------------
function Texto-Busqueda {
    param($Reglas, [string]$Texto, $Alias)
    $t = Normalizar $Texto
    $res = @()
    foreach ($r in $Reglas.Values) {
        $todo = Normalizar ("$($r.Id) $($r.Titulo) $($r.Origen -join ' ') $(Origen-Texto $r $Alias) $(@($r.Secciones.Values) -join ' ')")
        if ($t -eq '' -or $todo.Contains($t)) { $res += $r }
    }
    if ($res.Count -eq 0) { return "Ninguna regla contiene «$Texto»." }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("$($res.Count) regla(s)$(if ($t) { " con «$Texto»" } else { '' }):")
    foreach ($r in ($res | Sort-Object { $_.Id })) {
        $amb = $r.Ambito -join '+'
        $ori = Origen-Texto $r $Alias
        [void]$sb.AppendLine("$($r.Id) · $($r.Titulo) · $($r.Nivel) · $amb · $($r.Estado)$(if ($ori) { " · $ori" } else { '' })")
    }
    return $sb.ToString().TrimEnd()
}
