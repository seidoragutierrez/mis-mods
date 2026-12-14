# Comprobaciones genéricas (patron, ficheros, config) y evaluación de una regla.
#
# Resultado de una comprobación: @{ Estado = C|NC|P|N/A|?; Hallazgos = [...] }
# Hallazgo: @{ Comprobacion; Fichero; Linea; Mensaje; Fragmento; Estado = NC|P|? }

$script:MaxHallazgos = 50
$script:CacheLineas = @{}

function Lineas-De {
    param($P, [string]$Rel)
    if (-not $script:CacheLineas.ContainsKey($Rel)) {
        $t = $null
        try { $t = Leer-Texto (Ruta-Absoluta $P.Raiz $Rel) } catch { $t = $null }
        if ($null -eq $t) { $script:CacheLineas[$Rel] = $null }
        else { [string[]]$l = $t -split "\r?\n"; $script:CacheLineas[$Rel] = $l }
    }
    return , $script:CacheLineas[$Rel]
}

function Nuevo-Hallazgo {
    param([string]$Fichero, [int]$Linea, [string]$Mensaje, [string]$Fragmento = '', [string]$Estado = 'NC')
    return @{ Comprobacion = ''; Fichero = $Fichero; Linea = $Linea; Mensaje = $Mensaje; Fragmento = $Fragmento; Estado = $Estado }
}

function Resultado {
    param($Hallazgos, [int]$Examinados)
    $h = @($Hallazgos)
    $estado = 'N/A'
    if (@($h | Where-Object { $_.Estado -eq 'NC' }).Count -gt 0) { $estado = 'NC' }
    elseif (@($h | Where-Object { $_.Estado -eq '?' }).Count -gt 0) { $estado = '?' }
    elseif (@($h | Where-Object { $_.Estado -eq 'P' }).Count -gt 0) { $estado = 'P' }
    elseif ($Examinados -gt 0) { $estado = 'C' }
    return @{ Estado = $estado; Hallazgos = $h; Truncado = ($h.Count -ge $script:MaxHallazgos) }
}

# Ficheros a los que se aplica una comprobación: «en» (proyecto | web | raiz-web), «ficheros» y «excluir».
function Seleccionar-Ficheros {
    param($P, $C)
    $en = Valor-De $C 'en' 'proyecto'
    $base = @()
    switch ($en) {
        'web' { foreach ($w in $P.Webs) { $base += @(Ficheros-Bajo $P $w.Raiz) } }
        'raiz-web' { foreach ($w in $P.Webs) { $base += @(Ficheros-Bajo $P $w.Raiz_Web) } }
        default { $base = @($P.Ficheros) }
    }
    $base = @($base | Select-Object -Unique)
    $inc = Globs-ARegex @(Lista-De $C 'ficheros')
    $exc = Globs-ARegex @(Lista-De $C 'excluir')
    $soloGit = (Valor-De $C 'seguidos_git') -eq 'si'
    $res = [System.Collections.Generic.List[string]]::new()
    foreach ($f in $base) {
        if ($inc.Count -gt 0 -and -not (Coincide-Alguno $inc $f)) { continue }
        if ($exc.Count -gt 0 -and (Coincide-Alguno $exc $f)) { continue }
        if ($soloGit -and $P.EsGit -and -not $P.Seguidos.Contains($f)) { continue }
        $res.Add($f)
    }
    return , $res
}

function Comprobar-Patron {
    param($P, $C)
    $ficheros = Seleccionar-Ficheros $P $C
    $sens = (Valor-De $C 'mayusculas') -eq 'si'
    $buscar = Nuevos-Regex @(Lista-De $C 'buscar') -Sensible:$sens
    $y = Nuevos-Regex @(Lista-De $C 'y') -Sensible:$sens
    $no = Nuevos-Regex @(Lista-De $C 'no') -Sensible:$sens
    $siF = Nuevos-Regex @(Lista-De $C 'si_fichero') -Sensible:$sens
    $noSiF = Nuevos-Regex @(Lista-De $C 'no_si_fichero') -Sensible:$sens
    $modo = Valor-De $C 'modo' 'prohibido'
    $conComentarios = (Valor-De $C 'comentarios') -eq 'si'
    $mensaje = Valor-De $C 'mensaje' 'Patrón encontrado'
    $secreto = (Valor-De $C 'secreto') -eq 'si'
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    foreach ($f in $ficheros) {
        $lineas = Lineas-De $P $f
        if ($null -eq $lineas) { continue }
        $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
        if ($siF.Count -gt 0) {
            $ok = $false
            foreach ($l in $lineas) { if (Coincide-Alguno $siF $l) { $ok = $true; break } }
            if (-not $ok) { continue }
        }
        if ($noSiF.Count -gt 0) {
            $fuera = $false
            foreach ($l in $lineas) { if (Coincide-Alguno $noSiF $l) { $fuera = $true; break } }
            if ($fuera) { continue }
        }
        $examinados++
        if ($modo -eq 'obligatorio') {
            $encontrado = $false
            foreach ($l in $lineas) {
                if (-not $conComentarios -and (Es-Comentario $l $ext)) { continue }
                if (Coincide-Alguno $buscar $l) { $encontrado = $true; break }
            }
            if (-not $encontrado) { $hall.Add((Nuevo-Hallazgo $f 0 $mensaje)) }
        }
        else {
            for ($i = 0; $i -lt $lineas.Count; $i++) {
                $l = $lineas[$i]
                if (-not $conComentarios -and (Es-Comentario $l $ext)) { continue }
                if (-not (Coincide-Alguno $buscar $l)) { continue }
                if ($y.Count -gt 0 -and -not (Coincide-Alguno $y $l)) { continue }
                if ($no.Count -gt 0 -and (Coincide-Alguno $no $l)) { continue }
                $frag = if ($secreto) { '(oculto)' } else { Fragmento $l }
                $hall.Add((Nuevo-Hallazgo $f ($i + 1) $mensaje $frag))
                if ($hall.Count -ge $script:MaxHallazgos) { break }
            }
        }
        if ($hall.Count -ge $script:MaxHallazgos) { break }
    }
    return (Resultado $hall $examinados)
}

# ¿Protege este web.config su carpeta? (no sirve ni ejecuta nada)
function Es-ConfigProtectora {
    param([System.Xml.XmlDocument]$Doc)
    if ($null -eq $Doc) { return $false }
    if ($Doc.SelectNodes('//system.webServer/handlers/clear').Count -gt 0) { return $true }
    foreach ($h in $Doc.SelectNodes('//system.webServer/handlers[@accessPolicy]')) {
        if ($h.GetAttribute('accessPolicy') -notmatch '(?i)script|execute') { return $true }
    }
    foreach ($d in $Doc.SelectNodes('//authorization/deny')) { if ($d.GetAttribute('users') -eq '*') { return $true } }
    foreach ($d in $Doc.SelectNodes('//system.webServer/security/authorization/add')) {
        if ($d.GetAttribute('accessType') -ieq 'Deny' -and $d.GetAttribute('users') -eq '*') { return $true }
    }
    return $false
}

function Comprobar-Ficheros {
    param($P, $C)
    $en = Valor-De $C 'en' 'proyecto'
    $sens = (Valor-De $C 'mayusculas') -eq 'si'
    $rutas = Nuevos-Regex @(Lista-De $C 'rutas') -Sensible:$sens
    $protector = (Valor-De $C 'excepto_protector') -eq 'si'
    $mensaje = Valor-De $C 'mensaje' 'Fichero que no debería estar'
    $ambitos = @(@{ Raiz = ''; Web = $null })
    if ($en -eq 'web') { $ambitos = @($P.Webs | ForEach-Object { @{ Raiz = $_.Raiz; Web = $_ } }) }
    elseif ($en -eq 'raiz-web') { $ambitos = @($P.Webs | ForEach-Object { @{ Raiz = $_.Raiz_Web; Web = $_ } }) }
    if ($ambitos.Count -eq 0) { return (Resultado @() 0) }
    # solo_publicados: en una web con proyecto, solo lo que el proyecto publica (<Content>)
    $soloPub = (Valor-De $C 'solo_publicados') -eq 'si'
    $sel = Seleccionar-Ficheros $P $C
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    foreach ($a in $ambitos) {
        $r = $a.Raiz
        foreach ($f in $sel) {
            if (-not (Esta-Dentro $f $r)) { continue }
            if ($soloPub -and -not (Es-Publicado $a.Web $f)) { continue }
            $examinados++
            $rel = Relativa-A $f $r
            if ($rutas.Count -gt 0 -and -not (Coincide-Alguno $rutas $rel)) { continue }
            if ($protector -and (Nombre-De $f) -ieq 'web.config') {
                $doc = $null
                try { $doc = Cargar-Xml (Leer-Texto (Ruta-Absoluta $P.Raiz $f)) } catch { $doc = $null }
                if (Es-ConfigProtectora $doc) { continue }
            }
            $hall.Add((Nuevo-Hallazgo $f 0 $mensaje))
            if ($hall.Count -ge $script:MaxHallazgos) { break }
        }
    }
    if ($examinados -eq 0) { $examinados = 1 }
    return (Resultado $hall $examinados)
}

function Linea-De {
    param([string]$Texto, [string]$Patron, [int]$Vez = 1)
    if (-not $Texto) { return 0 }
    $re = Nuevo-Regex $Patron
    $l = $Texto -split "\r?\n"
    $vistas = 0
    for ($i = 0; $i -lt $l.Count; $i++) {
        $n = $re.Matches($l[$i]).Count
        if ($n -gt 0) { $vistas += $n; if ($vistas -ge $Vez) { return ($i + 1) } }
    }
    return 0
}

function Valor-Cabecera {
    param([System.Xml.XmlDocument]$Doc, [string]$Nombre)
    foreach ($n in $Doc.SelectNodes('//system.webServer/httpProtocol/customHeaders/add')) {
        if ($n.GetAttribute('name') -ieq $Nombre) { return $n.GetAttribute('value') }
    }
    return $null
}

# Evalúa una comprobación «config» sobre un documento. Devuelve $null si cumple o el mensaje si no.
function Evaluar-Config {
    param([System.Xml.XmlDocument]$Doc, $C)
    $cab = Valor-De $C 'cabecera'
    if ($cab) {
        $v = Valor-Cabecera $Doc $cab
        $cont = Valor-De $C 'contiene'
        $ok = ($null -ne $v) -and (-not $cont -or $v -match [regex]::Escape($cont))
        if (-not $ok -and (Valor-De $C 'o_cabecera')) {
            $v2 = Valor-Cabecera $Doc (Valor-De $C 'o_cabecera')
            $cont2 = Valor-De $C 'o_contiene'
            $ok = ($null -ne $v2) -and (-not $cont2 -or $v2 -match [regex]::Escape($cont2))
        }
        if ($ok) { return $null } else { return @{ Patron = 'customHeaders' } }
    }
    $quitar = Valor-De $C 'quitar_cabecera'
    if ($quitar) {
        if ($Doc.SelectNodes('//system.webServer/httpProtocol/customHeaders/clear').Count -gt 0) { return $null }
        foreach ($n in $Doc.SelectNodes('//system.webServer/httpProtocol/customHeaders/remove')) { if ($n.GetAttribute('name') -ieq $quitar) { return $null } }
        return @{ Patron = 'customHeaders|<httpProtocol' }
    }
    $verbo = Valor-De $C 'verbo_denegado'
    if ($verbo) {
        $verbs = $Doc.SelectSingleNode('//system.webServer/security/requestFiltering/verbs')
        if ($null -ne $verbs) {
            $permitido = $null
            foreach ($a in $verbs.SelectNodes('add')) { if ($a.GetAttribute('verb') -ieq $verbo) { $permitido = $a.GetAttribute('allowed') } }
            if ($permitido -ieq 'false') { return $null }
            if ($verbs.GetAttribute('allowUnlisted') -ieq 'false' -and $permitido -ine 'true') { return $null }
        }
        return @{ Patron = '<verbs|<requestFiltering' }
    }
    $exts = @(Lista-De $C 'extension_denegada')
    if ($exts.Count -gt 0) {
        $fe = $Doc.SelectSingleNode('//system.webServer/security/requestFiltering/fileExtensions')
        $faltan = @()
        foreach ($e in $exts) {
            $den = $false
            if ($null -ne $fe) {
                $perm = $null
                foreach ($a in $fe.SelectNodes('add')) { if ($a.GetAttribute('fileExtension') -ieq $e) { $perm = $a.GetAttribute('allowed') } }
                if ($perm -ieq 'false') { $den = $true }
                elseif ($fe.GetAttribute('allowUnlisted') -ieq 'false' -and $perm -ine 'true') { $den = $true }
            }
            if (-not $den) { $faltan += $e }
        }
        if ($faltan.Count -eq 0) { return $null }
        return @{ Patron = '<fileExtensions|<requestFiltering'; Extra = ($faltan -join ', ') }
    }
    $xp = Valor-De $C 'xpath'
    if (-not $xp) { throw 'comprobación config sin xpath, cabecera, quitar_cabecera, verbo_denegado ni extension_denegada' }
    $nodos = $Doc.SelectNodes($xp)
    $elem = ($xp -split '/')[-1] -replace '\[.*$', ''
    $patronLinea = "<$([regex]::Escape($elem))\b"
    $existe = Valor-De $C 'existe'
    if ($existe -eq 'si') { if ($nodos.Count -gt 0) { return $null } else { return @{ Patron = $patronLinea } } }
    if ($existe -eq 'no') { if ($nodos.Count -eq 0) { return $null } else { return @{ Patron = $patronLinea } } }
    $attr = Valor-De $C 'atributo'
    if (-not $attr) { throw "comprobación config «$xp» sin atributo ni existe" }
    $prohibido = @(Lista-De $C 'prohibido')
    $esperado = @(Lista-De $C 'esperado')
    $siFalta = Valor-De $C 'si_falta' $(if ($esperado.Count -gt 0) { 'no-cumple' } else { 'cumple' })
    # Solo cuentan los valores explícitos: un elemento repetido en un <location> sin el atributo lo
    # hereda. Si ninguno lo pone, decide «si_falta».
    $explicitos = @($nodos | Where-Object { $_.HasAttribute($attr) })
    if ($explicitos.Count -eq 0) { if ($siFalta -eq 'no-cumple') { return @{ Patron = $patronLinea } } else { return $null } }
    foreach ($n in $explicitos) {
        $v = $n.GetAttribute($attr)
        if ($prohibido.Count -gt 0 -and @($prohibido | Where-Object { $_ -ieq $v }).Count -gt 0) { return @{ Patron = $patronLinea; Extra = "$attr=$v" } }
        if ($esperado.Count -gt 0 -and @($esperado | Where-Object { $_ -ieq $v }).Count -eq 0) { return @{ Patron = $patronLinea; Extra = "$attr=$v" } }
    }
    return $null
}

function Comprobar-Config {
    param($P, $C)
    $cual = Valor-De $C 'configs' 'publicadas'
    $objetivos = [System.Collections.Generic.List[object]]::new()
    foreach ($w in $P.Webs) {
        if ($w.Tipo -ne 'webforms' -and $w.Tipo -ne 'aspnet') { continue }
        if ($cual -eq 'publicadas') { foreach ($pubC in $w.Publicadas) { $objetivos.Add($pubC) } }
        elseif ($cual -eq 'carpetas') {
            foreach ($f in (Ficheros-Bajo $P $w.Raiz)) {
                if ((Nombre-De $f) -ine 'web.config' -or (Carpeta-De $f) -eq $w.Raiz) { continue }
                $t = Leer-Texto (Ruta-Absoluta $P.Raiz $f)
                $d = $null; $e = ''
                try { $d = Cargar-Xml $t } catch { $e = 'XML no válido' }
                $objetivos.Add(@{ Fichero = $f; Xml = $d; Texto = $t; Base = $null; Error = $e })
            }
        }
    }
    if ($objetivos.Count -eq 0) { return (Resultado @() 0) }
    $mensaje = Valor-De $C 'mensaje' 'Configuración insegura'
    $hall = [System.Collections.Generic.List[object]]::new()
    foreach ($o in $objetivos) {
        if ($null -eq $o.Xml) { $hall.Add((Nuevo-Hallazgo $o.Fichero 0 "No se pudo evaluar: $($o.Error)" '' '?')); continue }
        $r = Evaluar-Config $o.Xml $C
        if ($null -eq $r) { continue }
        $linea = Linea-De $o.Texto $r.Patron
        $msg = $mensaje
        if ($r.ContainsKey('Extra') -and $r.Extra) { $msg = "$mensaje ($($r.Extra))" }
        $hall.Add((Nuevo-Hallazgo $o.Fichero $linea $msg))
    }
    return (Resultado $hall $objetivos.Count)
}

# ¿Aplica la regla (o la comprobación) a alguna tecnología del proyecto?
function Aplica-A {
    param($P, $Etiquetas)
    $e = @($Etiquetas)
    if ($e.Count -eq 0 -or $e -contains 'todas') { return $true }
    foreach ($x in $e) { if ($P.Etiquetas -contains $x) { return $true } }
    return $false
}

# Pilas del proyecto a las que aplica la regla: para «sin verificar en esta tecnología».
function Pilas-Aplicables {
    param($P, $Etiquetas)
    $e = @($Etiquetas)
    if ($e.Count -eq 0 -or $e -contains 'todas' -or $e -contains 'dotnet' -or $e -contains 'vb' -or $e -contains 'cs') {
        if ($e.Count -eq 0 -or $e -contains 'todas') { return , @($P.Pilas) }
        return , @($P.Pilas | Where-Object { $_ -notlike 'flutter-*' })
    }
    $res = @()
    foreach ($pila in $P.Pilas) {
        $tipo = ($pila -split '-')[0]
        if ($e -contains $tipo -or ($tipo -eq 'webforms' -and $e -contains 'aspnet') -or ($tipo -eq 'flutter' -and $e -contains 'dart')) { $res += $pila }
    }
    return , $res
}

function Ambito-Comprobacion {
    param($C)
    $a = Normalizar (Valor-De $C 'ambito' 'codigo')
    return $a
}

function Evaluar-Regla {
    param($P, $R)
    if (-not (Aplica-A $P $R.Aplica)) {
        return @{ Regla = $R; Estado = 'N/A'; Hallazgos = @(); Huella = ''; Motivo = 'no aplica a las tecnologías del proyecto'; Pilas = @(); Truncado = $false }
    }
    $todos = [System.Collections.Generic.List[object]]::new()
    $estados = [System.Collections.Generic.List[string]]::new()
    $truncado = $false
    foreach ($C in $R.Comprobaciones) {
        if ((Ambito-Comprobacion $C) -ne 'codigo') { continue }
        if (-not (Aplica-A $P @(Lista-De $C 'aplica'))) { continue }
        $cid = Valor-De $C 'id'
        try {
            switch (Valor-De $C 'tipo') {
                'patron' { $res = Comprobar-Patron $P $C }
                'ficheros' { $res = Comprobar-Ficheros $P $C }
                'config' { $res = Comprobar-Config $P $C }
                'especial' { $res = Comprobar-Especial $P $C }
            }
        }
        catch {
            $msg = Campo (Ocultar-Secretos $_.Exception.Message) 200
            $res = @{ Estado = '?'; Hallazgos = @((Nuevo-Hallazgo '' 0 "No se pudo comprobar: $msg" '' '?')) }
        }
        foreach ($h in $res.Hallazgos) { $h.Comprobacion = $cid; $todos.Add($h) }
        if ($res.ContainsKey('Truncado') -and $res.Truncado) { $truncado = $true }
        $estados.Add($res.Estado)
    }
    $estado = 'N/A'
    if ($estados -contains 'NC') { $estado = 'NC' }
    elseif ($estados -contains '?') { $estado = '?' }
    elseif ($estados -contains 'P') { $estado = 'P' }
    elseif ($estados -contains 'C') { $estado = 'C' }
    $orden = @($todos | Sort-Object @{ Expression = { $_.Fichero } }, @{ Expression = { $_.Linea } })
    $huella = ''
    if ($orden.Count -gt 0) { $huella = Huella @($orden | ForEach-Object { "$($_.Comprobacion)|$($_.Fichero)|$($_.Mensaje)|$($_.Fragmento)" }) }
    $motivo = ''
    if ($estado -eq 'N/A') { $motivo = 'no hay nada a lo que aplicarla' }
    return @{ Regla = $R; Estado = $estado; Hallazgos = $orden; Huella = $huella; Motivo = $motivo; Pilas = (Pilas-Aplicables $P $R.Aplica); Truncado = $truncado }
}
