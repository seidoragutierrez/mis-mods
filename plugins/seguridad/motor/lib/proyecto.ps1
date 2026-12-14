# Inventario del proyecto: ficheros, tecnologías, webs y configuraciones que se publican.

$script:CarpetasExcluidas = @('.git', '.vs', '.idea', '.vscode', 'bin', 'obj', 'packages', 'node_modules', '.seguridad', '.dart_tool', 'build', 'dist', '.claude')
$script:GuidWeb = '349c5851-65df-11da-9384-00065b846f21'
$script:ReConfigDesarrollo = '(?i)^web\.(debug|desarrollo|dev|develop|local|localhost)\.config$'

function Listar-SinGit {
    param([string]$Raiz)
    $res = [System.Collections.Generic.List[string]]::new()
    $pila = [System.Collections.Generic.Stack[string]]::new()
    $pila.Push('')
    while ($pila.Count -gt 0) {
        $rel = $pila.Pop()
        $abs = if ($rel -eq '') { $Raiz } else { Ruta-Absoluta $Raiz $rel }
        try {
            foreach ($d in [System.IO.Directory]::GetDirectories($abs)) {
                $info = New-Object System.IO.DirectoryInfo($d)
                if ($script:CarpetasExcluidas -contains $info.Name.ToLowerInvariant()) { continue }
                if (($info.Attributes -band [System.IO.FileAttributes]::ReparsePoint) -ne 0) { continue }
                $pila.Push($(if ($rel -eq '') { $info.Name } else { "$rel/$($info.Name)" }))
            }
            foreach ($f in [System.IO.Directory]::GetFiles($abs)) {
                $n = [System.IO.Path]::GetFileName($f)
                $res.Add($(if ($rel -eq '') { $n } else { "$rel/$n" }))
            }
        }
        catch { }
    }
    return , $res
}

function Abrir-Proyecto {
    param([string]$Ruta, [switch]$SinGit)
    $raiz = [System.IO.Path]::GetFullPath($Ruta).TrimEnd('\', '/')
    if (-not [System.IO.Directory]::Exists($raiz)) { throw "No existe la carpeta $raiz" }
    $p = @{
        Raiz = $raiz; Nombre = [System.IO.Path]::GetFileName($raiz); EsGit = $false; Commit = ''
        Ficheros = $null; Seguidos = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        Webs = @(); Pilas = @(); Etiquetas = @(); Proyectos = @()
    }
    $lista = $null
    $g = @{ Codigo = 1; Lineas = @() }
    if (-not $SinGit) { $g = Invocar-Git $raiz @('rev-parse', '--is-inside-work-tree') }
    if ($g.Codigo -eq 0 -and ($g.Lineas -join '').Trim() -eq 'true') {
        $p.EsGit = $true
        $c = Invocar-Git $raiz @('rev-parse', '--short', 'HEAD')
        if ($c.Codigo -eq 0) { $p.Commit = ($c.Lineas -join '').Trim() }
        $todos = Invocar-Git $raiz @('-c', 'core.quotepath=false', 'ls-files', '-co', '--exclude-standard')
        $seg = Invocar-Git $raiz @('-c', 'core.quotepath=false', 'ls-files')
        if ($todos.Codigo -eq 0) {
            $lista = [System.Collections.Generic.List[string]]::new()
            foreach ($l in $todos.Lineas) { if ($l) { $lista.Add($l) } }
            foreach ($l in $seg.Lineas) { if ($l) { [void]$p.Seguidos.Add($l) } }
        }
        else { $p.EsGit = $false }
    }
    if ($null -eq $lista) { $lista = Listar-SinGit $raiz }

    # Fuera: .seguridad/ y las carpetas de casos de prueba (con .seguridad-caso), salvo la raíz
    $casos = @($lista | Where-Object { (Nombre-De $_) -eq '.seguridad-caso' } | ForEach-Object { Carpeta-De $_ } | Where-Object { $_ -ne '' })
    $filtrada = [System.Collections.Generic.List[string]]::new()
    $vistos = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $lista) {
        if (-not $vistos.Add($f)) { continue }
        $partes = $f.Split('/')
        $fuera = $false
        for ($i = 0; $i -lt $partes.Count - 1; $i++) { if ($script:CarpetasExcluidas -contains $partes[$i].ToLowerInvariant()) { $fuera = $true; break } }
        if ($fuera) { continue }
        foreach ($c in $casos) { if (Esta-Dentro $f $c) { $fuera = $true; break } }
        if ($fuera) { continue }
        if (-not [System.IO.File]::Exists((Ruta-Absoluta $raiz $f))) { continue }
        $filtrada.Add($f)
    }
    $p.Ficheros = $filtrada
    $p.Conjunto = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    # Nombre real de cada fichero sin distinguir mayúsculas (en Linux el disco sí las distingue)
    $p.Real = [System.Collections.Generic.Dictionary[string, string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $filtrada) { [void]$p.Conjunto.Add($f); $p.Real[$f] = $f }
    Detectar-Tecnologias $p
    return $p
}

function Ficheros-Bajo {
    param($P, [string]$Carpeta)
    return @($P.Ficheros | Where-Object { Esta-Dentro $_ $Carpeta })
}

function Detectar-Tecnologias {
    param($P)
    $fich = $P.Ficheros
    $etq = [System.Collections.Generic.HashSet[string]]::new()
    [void]$etq.Add('todas')
    $webs = [System.Collections.Generic.List[object]]::new()
    $proyectos = [System.Collections.Generic.List[object]]::new()

    # Proyectos .NET
    foreach ($f in $fich) {
        $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
        if ($ext -ne '.vbproj' -and $ext -ne '.csproj') { continue }
        $txt = Leer-Texto (Ruta-Absoluta $P.Raiz $f)
        if ($null -eq $txt) { $txt = '' }
        $leng = if ($ext -eq '.vbproj') { 'vb' } else { 'cs' }
        $tipo = 'dotnet'
        if ($txt -match 'Sdk\s*=\s*"Microsoft\.NET\.Sdk\.BlazorWebAssembly"' -or $txt -match 'Microsoft\.AspNetCore\.Components\.WebAssembly"') { $tipo = 'blazorwasm' }
        elseif ($txt -match 'Sdk\s*=\s*"Microsoft\.NET\.Sdk\.Web"') { $tipo = 'aspnetcore' }
        elseif ($txt -match $script:GuidWeb -or $txt -match '<UseIISExpress>') { $tipo = 'aspnet' }
        $proyectos.Add(@{ Fichero = $f; Carpeta = (Carpeta-De $f); Lenguaje = $leng; Tipo = $tipo })
        [void]$etq.Add('dotnet'); [void]$etq.Add($leng)
    }
    foreach ($f in $fich) {
        $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
        if ($ext -eq '.vb') { [void]$etq.Add('vb'); [void]$etq.Add('dotnet') }
        elseif ($ext -eq '.cs') { [void]$etq.Add('cs'); [void]$etq.Add('dotnet') }
        elseif ($ext -eq '.dart') { [void]$etq.Add('dart') }
    }

    # Webs ASP.NET (.NET Framework): carpeta con web.config y Global.asax, proyecto web o páginas
    $candidatas = @($fich | Where-Object { (Nombre-De $_) -ieq 'web.config' } | ForEach-Object { Carpeta-De $_ } | Sort-Object { $_.Length })
    foreach ($c in $candidatas) {
        $yaDentro = $false
        foreach ($w in $webs) { if ($w.Raiz -ne $c -and (Esta-Dentro "$c/x" $w.Raiz)) { $yaDentro = $true; break } }
        if ($yaDentro) { continue }
        $directos = @($fich | Where-Object { (Carpeta-De $_) -eq $c })
        $tieneGlobal = @($directos | Where-Object { (Nombre-De $_) -ieq 'Global.asax' }).Count -gt 0
        $proy = @($proyectos | Where-Object { $_.Carpeta -eq $c })
        $tieneProyWeb = @($proy | Where-Object { $_.Tipo -eq 'aspnet' }).Count -gt 0
        $paginas = @($directos | Where-Object { $_ -match '(?i)\.(aspx|ashx|asmx|svc)$' }).Count -gt 0
        if (-not ($tieneGlobal -or $tieneProyWeb -or $paginas)) { continue }
        $bajo = @(Ficheros-Bajo $P $c)
        $leng = 'cs'
        if (@($proy | Where-Object { $_.Lenguaje -eq 'vb' }).Count -gt 0) { $leng = 'vb' }
        elseif ($proy.Count -eq 0 -and @($bajo | Where-Object { $_ -match '(?i)\.vb$' }).Count -gt @($bajo | Where-Object { $_ -match '(?i)\.cs$' }).Count) { $leng = 'vb' }
        $esWebForms = @($bajo | Where-Object { $_ -match '(?i)\.aspx$' }).Count -gt 0
        $tipo = if ($esWebForms) { 'webforms' } else { 'aspnet' }
        $web = @{ Raiz = $c; Raiz_Web = $c; Tipo = $tipo; Lenguaje = $leng; Pila = "$tipo-$leng"; Configs = @(); Publicadas = @(); Publicados = $null; PublicadosPatrones = @() }
        # Proyecto web (.vbproj/.csproj): solo se publica lo que está como <Content>
        foreach ($pw in @($proy | Where-Object { $_.Tipo -eq 'aspnet' })) { Leer-Publicados $P $web $pw }
        $webs.Add($web)
        [void]$etq.Add('aspnet'); if ($esWebForms) { [void]$etq.Add('webforms') }
    }
    foreach ($pr in $proyectos) {
        if ($pr.Tipo -eq 'aspnetcore' -or $pr.Tipo -eq 'blazorwasm') {
            $wr = if ($pr.Carpeta -eq '') { 'wwwroot' } else { "$($pr.Carpeta)/wwwroot" }
            $webs.Add(@{ Raiz = $pr.Carpeta; Raiz_Web = $wr; Tipo = $pr.Tipo; Lenguaje = $pr.Lenguaje; Pila = "$($pr.Tipo)-$($pr.Lenguaje)"; Configs = @(); Publicadas = @() })
            [void]$etq.Add($pr.Tipo)
        }
    }
    # Flutter
    foreach ($f in $fich) {
        if ((Nombre-De $f) -ine 'pubspec.yaml') { continue }
        $t = Leer-Texto (Ruta-Absoluta $P.Raiz $f)
        if ($t -and $t -match '(?m)^\s*(flutter:|sdk:\s*flutter)') { [void]$etq.Add('flutter') }
    }

    # Pilas: una por web y una por proyecto .NET que no es web
    $pilas = [System.Collections.Generic.HashSet[string]]::new()
    foreach ($w in $webs) { [void]$pilas.Add($w.Pila) }
    foreach ($pr in $proyectos) {
        $esWeb = $false
        foreach ($w in $webs) { if ($w.Raiz -eq $pr.Carpeta) { $esWeb = $true; break } }
        if (-not $esWeb) { [void]$pilas.Add("dotnet-$($pr.Lenguaje)") }
    }
    if ($etq.Contains('flutter')) { [void]$pilas.Add('flutter-dart') }
    # Código suelto, sin proyecto ni web
    if ($pilas.Count -eq 0) {
        if ($etq.Contains('vb')) { [void]$pilas.Add('dotnet-vb') }
        if ($etq.Contains('cs')) { [void]$pilas.Add('dotnet-cs') }
    }

    $P.Webs = $webs.ToArray()
    $P.Proyectos = $proyectos.ToArray()
    $P.Etiquetas = @($etq)
    $P.Pilas = @($pilas | Sort-Object)
    foreach ($w in $P.Webs) { Preparar-Configs $P $w }
}

# Ficheros que publica un proyecto web: sus <Content Include="...">.
function Leer-Publicados {
    param($P, $Web, $Proyecto)
    $t = Leer-Texto (Ruta-Absoluta $P.Raiz $Proyecto.Fichero)
    if ($null -eq $t) { return }
    if ($null -eq $Web.Publicados) { $Web.Publicados = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase) }
    $patrones = @($Web.PublicadosPatrones)
    foreach ($m in [regex]::Matches($t, '<Content\s+Include="([^"]+)"')) {
        $rel = [System.Uri]::UnescapeDataString($m.Groups[1].Value).Replace('\', '/')
        if ($rel.StartsWith('../')) { continue }
        $abs = if ($Proyecto.Carpeta -eq '') { $rel } else { "$($Proyecto.Carpeta)/$rel" }
        if ($abs.Contains('*')) { $patrones += (Nuevo-Regex (Convertir-Glob $abs)) } else { [void]$Web.Publicados.Add($abs) }
    }
    $Web.PublicadosPatrones = $patrones
}

# ¿Se publica el fichero? Sin proyecto web, todo lo de la carpeta se publica.
function Es-Publicado {
    param($Web, [string]$Fichero)
    if ($null -eq $Web -or $null -eq $Web.Publicados) { return $true }
    if ($Web.Publicados.Contains($Fichero)) { return $true }
    foreach ($re in $Web.PublicadosPatrones) { if ($re.IsMatch($Fichero)) { return $true } }
    return $false
}

# ¿Es una transformación XDT (Web.Release.config)?
function Es-Xdt {
    param([System.Xml.XmlDocument]$Doc)
    return ($Doc.OuterXml -match 'http://schemas\.microsoft\.com/XML-Document-Transform')
}

function Preparar-Configs {
    param($P, $Web)
    if ($Web.Tipo -ne 'webforms' -and $Web.Tipo -ne 'aspnet') { return }
    $c = $Web.Raiz
    $todas = @($P.Ficheros | Where-Object { (Carpeta-De $_) -eq $c -and (Nombre-De $_) -match '(?i)^web(\.[^.]+)*\.config$' })
    $base = @($todas | Where-Object { (Nombre-De $_) -ieq 'web.config' }) | Select-Object -First 1
    $variantes = @($todas | Where-Object { (Nombre-De $_) -ine 'web.config' })
    $publicables = @($variantes | Where-Object { (Nombre-De $_) -notmatch $script:ReConfigDesarrollo })
    $docBase = $null
    $textoBase = $null
    if ($base) {
        $textoBase = Leer-Texto (Ruta-Absoluta $P.Raiz $base)
        try { $docBase = Cargar-Xml $textoBase } catch { $docBase = $null }
    }
    $pub = [System.Collections.Generic.List[object]]::new()
    if ($publicables.Count -eq 0) {
        if ($base) { $pub.Add(@{ Fichero = $base; Xml = $docBase; Texto = $textoBase; Base = $null; Error = $(if ($null -eq $docBase) { 'XML no válido' } else { '' }) }) }
    }
    else {
        foreach ($v in $publicables) {
            $t = Leer-Texto (Ruta-Absoluta $P.Raiz $v)
            $doc = $null; $err = ''; $esXdt = $false
            try { $doc = Cargar-Xml $t } catch { $err = 'XML no válido' }
            if ($null -ne $doc -and (Es-Xdt $doc)) {
                $esXdt = $true
                if ($null -eq $docBase) { $err = 'transformación sin Web.config base válido'; $doc = $null }
                else {
                    try { $doc = Aplicar-Xdt $docBase $doc } catch { $err = "transformación no aplicable: $($_.Exception.Message)"; $doc = $null }
                }
            }
            $pub.Add(@{ Fichero = $v; Xml = $doc; Texto = $t; Base = $(if ($esXdt) { $base } else { $null }); Error = $err })
        }
    }
    $Web.Configs = @($todas)
    $Web.Publicadas = $pub.ToArray()
}

# --- Transformaciones XDT: subconjunto habitual (Replace, Insert, InsertIfMissing, Remove,
# RemoveAll, SetAttributes, RemoveAttributes; Locator Match). Lo demás se ignora.
$script:NsXdt = 'http://schemas.microsoft.com/XML-Document-Transform'

function Aplicar-Xdt {
    param([System.Xml.XmlDocument]$Base, [System.Xml.XmlDocument]$Transformacion)
    $res = New-Object System.Xml.XmlDocument
    $res.XmlResolver = $null
    $res.LoadXml($Base.OuterXml)
    Xdt-Nodo $Transformacion.DocumentElement $res.DocumentElement $res
    return $res
}

function Xdt-Limpio {
    param([System.Xml.XmlElement]$Elem, [System.Xml.XmlDocument]$Doc)
    $copia = $Doc.ImportNode($Elem, $true)
    foreach ($n in @($copia.SelectNodes('descendant-or-self::*'))) {
        foreach ($a in @($n.Attributes)) { if ($a.NamespaceURI -eq $script:NsXdt -or $a.Name -eq 'xmlns:xdt') { [void]$n.Attributes.Remove($a) } }
    }
    return $copia
}

function Xdt-Coincidencias {
    param([System.Xml.XmlElement]$ElemT, [System.Xml.XmlElement]$PadreB)
    $nombre = $ElemT.LocalName
    $cands = @($PadreB.ChildNodes | Where-Object { $_.NodeType -eq 'Element' -and $_.LocalName -eq $nombre })
    $loc = $ElemT.GetAttribute('Locator', $script:NsXdt)
    if ($loc -match '^\s*Match\((.+)\)\s*$') {
        $attrs = @($Matches[1].Split(',') | ForEach-Object { $_.Trim() })
        $cands = @($cands | Where-Object { $e = $_; @($attrs | Where-Object { $e.GetAttribute($_) -ne $ElemT.GetAttribute($_) }).Count -eq 0 })
    }
    return , $cands
}

function Xdt-Nodo {
    param([System.Xml.XmlElement]$NodoT, [System.Xml.XmlElement]$PadreB, [System.Xml.XmlDocument]$Doc)
    foreach ($hijo in @($NodoT.ChildNodes)) {
        if ($hijo.NodeType -ne 'Element') { continue }
        $tr = $hijo.GetAttribute('Transform', $script:NsXdt)
        $coinc = Xdt-Coincidencias $hijo $PadreB
        $op = ($tr -replace '\(.*$', '').Trim()
        $args1 = @()
        if ($tr -match '\((.*)\)') { $args1 = @($Matches[1].Split(',') | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
        switch ($op) {
            'Replace' { if ($coinc.Count -gt 0) { [void]$PadreB.ReplaceChild((Xdt-Limpio $hijo $Doc), $coinc[0]) } }
            'Insert' { [void]$PadreB.AppendChild((Xdt-Limpio $hijo $Doc)) }
            'InsertIfMissing' { if ($coinc.Count -eq 0) { [void]$PadreB.AppendChild((Xdt-Limpio $hijo $Doc)) } }
            'Remove' { if ($coinc.Count -gt 0) { [void]$PadreB.RemoveChild($coinc[0]) } }
            'RemoveAll' { foreach ($c in $coinc) { [void]$PadreB.RemoveChild($c) } }
            'SetAttributes' {
                foreach ($c in $coinc) {
                    foreach ($a in @($hijo.Attributes)) {
                        if ($a.NamespaceURI -eq $script:NsXdt -or $a.Name -like 'xmlns*') { continue }
                        if ($args1.Count -gt 0 -and $args1 -notcontains $a.Name) { continue }
                        $c.SetAttribute($a.Name, $a.Value)
                    }
                }
            }
            'RemoveAttributes' { foreach ($c in $coinc) { foreach ($n in $args1) { $c.RemoveAttribute($n) } } }
            '' {
                if ($coinc.Count -gt 0) { Xdt-Nodo $hijo $coinc[0] $Doc }
            }
            default { }
        }
    }
}
