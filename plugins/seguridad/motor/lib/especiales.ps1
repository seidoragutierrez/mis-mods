# Comprobaciones especiales: lógica que no cabe en un patrón. Se usan desde las reglas con
#   tipo: especial
#   función: <nombre>
# Nunca devuelven el valor de un secreto: solo dónde está.

function Comprobar-Especial {
    param($P, $C)
    $f = Valor-De $C 'funcion'
    switch ($f) {
        'subidas' { return (Esp-Subidas $P $C) }
        'rutas-datos' { return (Esp-RutasDatos $P $C) }
        'datos-en-web' { return (Esp-DatosEnWeb $P $C) }
        'secretos-config' { return (Esp-SecretosConfig $P $C) }
        'secretos-en-web' { return (Esp-SecretosEnWeb $P $C) }
        'huerfanos' { return (Esp-Huerfanos $P $C) }
        'compilado-sin-pagina' { return (Esp-CompiladoSinPagina $P $C) }
        'sql-concatenado' { return (Esp-SqlConcatenado $P $C) }
        default { throw "función especial desconocida: $f" }
    }
}

function Webs-Framework {
    param($P)
    return , @($P.Webs | Where-Object { $_.Tipo -eq 'webforms' -or $_.Tipo -eq 'aspnet' })
}

function Texto-De {
    param($P, [string]$Rel)
    $l = Lineas-De $P $Rel
    if ($null -eq $l) { return $null }
    return ($l -join "`n")
}

# Primera línea (1..n) que cumple la expresión, sin contar comentarios; 0 si ninguna.
function Primera-Linea {
    param($Lineas, $Regex, [string]$Extension)
    if ($null -eq $Lineas) { return 0 }
    for ($i = 0; $i -lt $Lineas.Count; $i++) {
        if (Es-Comentario $Lineas[$i] $Extension) { continue }
        if ($Regex.IsMatch($Lineas[$i])) { return ($i + 1) }
    }
    return 0
}

# --- Rutas: ¿dentro de la web? --------------------------------------------------------------
# dentro: virtual (~ o /), relativa (a la carpeta de la web) o absoluta bajo inetpub/wwwroot.
function Clasificar-Ruta {
    param([string]$Valor)
    $v = $Valor.Trim()
    if ($v -eq '' -or $v -match '^(?i)(true|false|\d+([.,]\d+)?)$' -or $v -match '^\w+://') { return 'no-ruta' }
    if ($v.StartsWith('~') -or ($v.StartsWith('/') -and -not $v.StartsWith('//'))) { return 'dentro' }
    if ($v -match '^\$\{basedir\}') { return 'dentro' }
    if ($v -match '^[A-Za-z]:[\\/]') {
        if ($v -match '(?i)[\\/](inetpub|wwwroot)([\\/]|$)') { return 'dentro' }
        return 'fuera'
    }
    if ($v.StartsWith('\\') -or $v.StartsWith('//')) { return 'fuera' }
    if ($v -match '^[\w .\-\\/]+$') { return 'dentro' }
    return 'no-ruta'
}

$script:ReClaveRuta = Nuevo-Regex '(ruta|path|dir$|dir_|_dir|directorio|directory|carpeta|folder|ubicaci|location)'
$script:ReClaveExcluida = Nuevo-Regex '(modelo|plantilla|template|footer|logo|imagen|image|img|css|style|estilo|icon|font|url|uri|http|virtual|login|redirect|pagina|page)'
$script:ReClaveSubidas = Nuevo-Regex '(upl|upload|subid)'

# --- Subidas de ficheros ----------------------------------------------------------------------
$script:ReSubida = Nuevo-Regex '\bRequest\.Files\b|\bHttpPostedFile(Base)?\b|\bIFormFile(Collection)?\b|\.PostedFile\b|\bReadAsMultipartAsync\b|\bMultipartFormDataStreamProvider\b'
$script:ReGuardar = Nuevo-Regex '\.SaveAs\s*\(|\.CopyTo(Async)?\s*\(|File\.(WriteAllBytes|Create|OpenWrite)\s*\('
$script:ReRaizWeb = Nuevo-Regex 'MapPath\s*\(\s*\$?"\s*[~/]|AppDomainAppPath|AppDomain\.CurrentDomain\.BaseDirectory|\bWebRootPath\b|ApplicationPhysicalPath'
$script:ReSesion = Nuevo-Regex 'Session\s*[\(\[]|\.Session\b|New\s+\w*Sesi[oó]n\b|IsAuthenticated|User\.Identity|\[Authorize|<Authorize|HttpContext\.Current\.User|Context\.User\b'
$script:ReSesionPropia = Nuevo-Regex 'Session\s*[\(\[]|\.Session\b|New\s+\w*Sesi[oó]n\b'
$script:ReEstadoSesion = Nuevo-Regex 'IRequiresSessionState|IReadOnlySessionState'
$script:ReExtension = Nuevo-Regex 'GetExtension\s*\(|\.Extension\b|Extensi[oó]n(es)?(Permitid|Valid|Admitid|Aceptad)|(Allowed|Valid|Permitted|Accepted)Extensions?|EndsWith\s*\(\s*"\.'
$script:ReNombreCliente = Nuevo-Regex '(SaveAs|Path\.Combine|MapPath|File\.\w+|FileStream)\s*\(.*\.FileName\b'
$script:ReTamano = Nuevo-Regex 'ContentLength|\.Length\b|RequestSizeLimit|MultipartBodyLengthLimit|maxRequestLength|MaxRequestBodySize'
$script:ReControlador = Nuevo-Regex '\b(ControllerBase|ApiController|Controller)\b'
$script:ReManejador = Nuevo-Regex 'IHttpHandler'
$script:ReCarpetaSubidas = Nuevo-Regex '^(upload|uploads|uploadfiles|subida|subidas|ficherossubidos)$'

# Línea (0..n-1) donde se construye una ruta de la web que acaba en un guardado; -1 si ninguna.
$script:ReAsignacion = Nuevo-Regex '^\s*(?:(?:Dim|Private|Public|Friend|Static|Protected|Shared|var|string|String|const|Const)\s+)*(\w+)(?:\s+As\s+(?:New\s+)?[\w.]+(?:\(\))?)?\s*=\s*(.+)$'
$script:ReIndice = Nuevo-Regex '^\s*(\w+)\s*[\(\[][^=]*[\)\]]\s*=\s*(.+)$'
$script:ReColeccion = Nuevo-Regex '^\s*(?:Me\.|this\.)?(\w+)\.(Add|Insert|Push|Enqueue|AddRange|TryAdd)\s*\((.*)$'
$script:ReParaCada = Nuevo-Regex '^\s*(?:For\s+Each\s+(\w+)(?:\s+As\s+.+?)?\s+In\s+(?:Me\.)?(\w+)|foreach\s*\(\s*(?:var|[\w<>,.\s\[\]]+?)\s+(\w+)\s+in\s+(?:this\.)?(\w+))'

# Línea donde nació la ruta de la web que lleva el texto (directa o por una variable); -1 si ninguna.
function Origen-En {
    param([string]$Texto, $Vars, [int]$Linea)
    if ($script:ReRaizWeb.IsMatch($Texto)) { return $Linea }
    foreach ($k in @($Vars.Keys)) { if ($Texto -match "\b$([regex]::Escape($k))\b") { return $Vars[$k] } }
    return -1
}

# Línea (0..n-1) donde se construye una ruta de la web que acaba en un guardado; -1 si ninguna.
# Sigue la ruta por asignaciones, colecciones (.Add, índice) y bucles For Each.
function Origen-Web {
    param($Lineas, [string]$Extension)
    $guardados = @()
    for ($i = 0; $i -lt $Lineas.Count; $i++) {
        if (-not (Es-Comentario $Lineas[$i] $Extension) -and $script:ReGuardar.IsMatch($Lineas[$i])) { $guardados += $i }
    }
    if ($guardados.Count -eq 0) { return -1 }
    $vars = @{}
    for ($pase = 0; $pase -lt 4; $pase++) {
        for ($i = 0; $i -lt $Lineas.Count; $i++) {
            $l = $Lineas[$i]
            if (Es-Comentario $l $Extension) { continue }
            $v = $null; $rhs = $null
            $m = $script:ReAsignacion.Match($l)
            if ($m.Success) { $v = $m.Groups[1].Value; $rhs = $m.Groups[2].Value }
            else {
                $m = $script:ReIndice.Match($l)
                if ($m.Success) { $v = $m.Groups[1].Value; $rhs = $m.Groups[2].Value }
                else {
                    $m = $script:ReColeccion.Match($l)
                    if ($m.Success) { $v = $m.Groups[1].Value; $rhs = $m.Groups[3].Value }
                    else {
                        $m = $script:ReParaCada.Match($l)
                        if ($m.Success) {
                            $lv = if ($m.Groups[1].Success) { $m.Groups[1].Value } else { $m.Groups[3].Value }
                            $col = if ($m.Groups[2].Success) { $m.Groups[2].Value } else { $m.Groups[4].Value }
                            if ($vars.ContainsKey($col) -and -not $vars.ContainsKey($lv)) { $vars[$lv] = $vars[$col] }
                        }
                        continue
                    }
                }
            }
            if ($vars.ContainsKey($v) -or $v -match '^(?i)(if|while|until|for|return|case|select|elseif)$') { continue }
            $o = Origen-En $rhs $vars $i
            if ($o -ge 0) { $vars[$v] = $o }
        }
    }
    foreach ($g in $guardados) {
        $o = Origen-En $Lineas[$g] $vars $g
        if ($o -ge 0) { return $o }
    }
    return -1
}

function Esp-Subidas {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    $politicaGlobal = $false
    foreach ($f in $P.Ficheros) {
        if ((Nombre-De $f) -match '(?i)^(Program|Startup)\.cs$') {
            $t = Texto-De $P $f
            if ($t -and $t -match 'FallbackPolicy|RequireAuthenticatedUser|RequireAuthorization\s*\(') { $politicaGlobal = $true }
        }
    }
    foreach ($w in $P.Webs) {
        $limiteConfig = $false
        foreach ($pub in $w.Publicadas) {
            if ($null -eq $pub.Xml) { continue }
            if ($pub.Xml.SelectNodes('//system.web/httpRuntime[@maxRequestLength]').Count -gt 0 -or $pub.Xml.SelectNodes('//requestFiltering/requestLimits[@maxAllowedContentLength]').Count -gt 0) { $limiteConfig = $true }
        }
        $codigo = @(Ficheros-Bajo $P $w.Raiz | Where-Object { $_ -match '(?i)\.(vb|cs)$' -and $_ -notmatch '(?i)\.designer\.(vb|cs)$' })
        foreach ($f in $codigo) {
            $lin = Lineas-De $P $f
            if ($null -eq $lin) { continue }
            $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
            if ((Primera-Linea $lin $script:ReSubida $ext) -eq 0) { continue }
            $examinados++
            $nombre = Nombre-De $f
            $esManejador = ($nombre -match '(?i)\.(ashx|asmx)\.(vb|cs)$') -or ((Primera-Linea $lin $script:ReManejador $ext) -gt 0)
            $esControlador = (Primera-Linea $lin $script:ReControlador $ext) -gt 0 -and $f -match '(?i)controller'
            # 1. Identidad
            if ($esManejador -or $esControlador) {
                $lSesion = Primera-Linea $lin $script:ReSesion $ext
                if ($lSesion -eq 0 -and -not ($esControlador -and $politicaGlobal)) {
                    $hall.Add((Nuevo-Hallazgo $f 0 'El punto de subida no comprueba la sesión ni la identidad de quien sube'))
                }
                elseif ($esManejador -and (Primera-Linea $lin $script:ReSesionPropia $ext) -gt 0 -and (Primera-Linea $lin $script:ReEstadoSesion $ext) -eq 0) {
                    $hall.Add((Nuevo-Hallazgo $f 0 'Usa la sesión sin IRequiresSessionState: en un handler la sesión llega vacía'))
                }
            }
            # 2. Lista blanca de extensiones
            if ((Primera-Linea $lin $script:ReExtension $ext) -eq 0) {
                $hall.Add((Nuevo-Hallazgo $f 0 'No comprueba la extensión del fichero: hace falta una lista blanca'))
            }
            # 3. Nombre del navegador en la ruta
            for ($i = 0; $i -lt $lin.Count; $i++) {
                if (Es-Comentario $lin[$i] $ext) { continue }
                if ($script:ReNombreCliente.IsMatch($lin[$i]) -and $lin[$i] -notmatch 'GetFileName\s*\(') {
                    $hall.Add((Nuevo-Hallazgo $f ($i + 1) 'Usa el nombre que manda el navegador para construir la ruta' (Fragmento $lin[$i])))
                }
            }
            # 4. Destino dentro de la web: la ruta que llega a SaveAs/CopyTo sale de MapPath o de la
            #    raíz de la web, en la misma línea o a través de variables
            $origen = Origen-Web $lin $ext
            if ($origen -ge 0) { $hall.Add((Nuevo-Hallazgo $f ($origen + 1) 'Guarda los ficheros subidos dentro de la web' (Fragmento $lin[$origen]))) }
            # 5. Límite de tamaño
            if (-not $limiteConfig -and (Primera-Linea $lin $script:ReTamano $ext) -eq 0) {
                $hall.Add((Nuevo-Hallazgo $f 0 'No limita el tamaño de lo que se sube'))
            }
        }
        # Carpeta de subidas configurada dentro de la web
        foreach ($pub in $w.Publicadas) {
            if ($null -eq $pub.Xml) { continue }
            foreach ($a in $pub.Xml.SelectNodes('//appSettings/add[@key]')) {
                $k = $a.GetAttribute('key')
                if (-not $script:ReClaveSubidas.IsMatch($k) -or -not $script:ReClaveRuta.IsMatch($k)) { continue }
                $v = $a.GetAttribute('value')
                if ((Clasificar-Ruta $v) -eq 'dentro') {
                    $examinados++
                    $hall.Add((Nuevo-Hallazgo $pub.Fichero (Linea-De $pub.Texto ([regex]::Escape("key=`"$k`""))) "La carpeta de subidas «$k» está dentro de la web: $v"))
                }
            }
        }
        # Carpetas de subidas dentro de la web: tienen que impedir servir y ejecutar
        $carpetas = @(Ficheros-Bajo $P $w.Raiz_Web | ForEach-Object { Carpeta-De $_ } | Where-Object { $_ -ne '' -and $script:ReCarpetaSubidas.IsMatch((Nombre-De $_)) } | Select-Object -Unique)
        foreach ($cp in $carpetas) {
            $examinados++
            $wc = @($P.Ficheros | Where-Object { (Carpeta-De $_) -eq $cp -and (Nombre-De $_) -ieq 'web.config' }) | Select-Object -First 1
            $doc = $null
            if ($wc) { try { $doc = Cargar-Xml (Leer-Texto (Ruta-Absoluta $P.Raiz $wc)) } catch { $doc = $null } }
            if (-not (Es-ConfigProtectora $doc)) {
                $hall.Add((Nuevo-Hallazgo "$cp/" 0 'Carpeta de subidas dentro de la web sin un web.config que impida servir y ejecutar lo que hay en ella'))
            }
        }
    }
    return (Resultado $hall $examinados)
}

# --- Rutas de datos y log en las configuraciones que se publican --------------------------------
function Esp-RutasDatos {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    foreach ($w in (Webs-Framework $P)) {
        foreach ($pub in $w.Publicadas) {
            if ($null -eq $pub.Xml) { $hall.Add((Nuevo-Hallazgo $pub.Fichero 0 "No se pudo evaluar: $($pub.Error)" '' '?')); continue }
            $examinados++
            foreach ($a in $pub.Xml.SelectNodes('//appSettings/add[@key]')) {
                $k = $a.GetAttribute('key')
                if (-not $script:ReClaveRuta.IsMatch($k) -or $script:ReClaveExcluida.IsMatch($k)) { continue }
                $v = $a.GetAttribute('value')
                if ((Clasificar-Ruta $v) -eq 'dentro') {
                    $hall.Add((Nuevo-Hallazgo $pub.Fichero (Linea-De $pub.Texto ([regex]::Escape("key=`"$k`""))) "«$k» apunta dentro de la web: $v"))
                }
            }
            $logs = @()
            foreach ($n in $pub.Xml.SelectNodes('//appender/file[@value]')) { $logs += , @($n.GetAttribute('value'), '<file') }
            foreach ($n in $pub.Xml.SelectNodes('//appender/param[@value]')) { if ($n.GetAttribute('name') -ieq 'File') { $logs += , @($n.GetAttribute('value'), '<param') } }
            foreach ($n in $pub.Xml.SelectNodes("//*[local-name()='target'][@fileName]")) { $logs += , @($n.GetAttribute('fileName'), 'fileName=') }
            foreach ($n in $pub.Xml.SelectNodes('//system.diagnostics//add[@initializeData]')) {
                $v = $n.GetAttribute('initializeData'); if ($v -match '(?i)\.(log|txt|csv|xml)$') { $logs += , @($v, 'initializeData') }
            }
            foreach ($l in $logs) {
                if ((Clasificar-Ruta $l[0]) -eq 'dentro') {
                    $hall.Add((Nuevo-Hallazgo $pub.Fichero (Linea-De $pub.Texto ([regex]::Escape($l[1]))) "El log se escribe dentro de la web: $($l[0])"))
                }
            }
        }
    }
    return (Resultado $hall $examinados)
}

# --- Ficheros de datos dentro de la web que IIS puede servir -----------------------------------
$script:ExtDatos = @('.txt', '.log', '.xml', '.json', '.csv', '.tsv', '.xls', '.xlsx', '.zip', '.7z', '.rar', '.bak', '.old', '.sql', '.mdb', '.db', '.sqlite', '.ini', '.dat', '.tmp')
# Extensiones de datos que IIS sirve sin configurar nada (tienen tipo MIME por defecto). Las demás
# (.log, .sql, .bak...) solo se sirven si la configuración les añade un mimeMap.
$script:ExtServidasIis = @('.txt', '.xml', '.json', '.csv', '.xls', '.xlsx', '.zip')
$script:ExtDatosCore = @('.bak', '.old', '.sql', '.db', '.sqlite', '.log', '.zip', '.7z', '.rar', '.mdb', '.tmp')
$script:ExtDenegadasIis = @('.mdb', '.config', '.cs', '.vb', '.resx', '.resources', '.licx', '.sitemap')
$script:SegmentosEstaticos = @('bin', 'obj', 'packages', 'node_modules', 'scripts', 'content', 'styles', 'css', 'js', 'fonts', 'img', 'images', 'imagenes', 'app_data', 'app_code', 'app_globalresources', 'app_localresources', 'app_browsers', 'app_webreferences', 'properties', 'my project', '.well-known')
$script:NombresPublicos = @('robots.txt', 'sitemap.xml', 'humans.txt', 'security.txt', 'manifest.json', 'browserconfig.xml', 'packages.config', 'crossdomain.xml', 'clientaccesspolicy.xml', 'site.webmanifest')

function Esta-Bloqueado {
    param($P, $W, [string]$Fichero, $Pub)
    $ext = [System.IO.Path]::GetExtension($Fichero).ToLowerInvariant()
    if ($script:ExtDenegadasIis -contains $ext) { return $true }
    # web.config protector en la carpeta o en una superior (dentro de la web)
    $carpeta = Carpeta-De $Fichero
    while ($carpeta -ne '' -and (Esta-Dentro "$carpeta/x" $W.Raiz) -and $carpeta -ne $W.Raiz) {
        $wc = "$carpeta/web.config"
        if ($P.Real.ContainsKey($wc)) {
            $doc = $null
            try { $doc = Cargar-Xml (Leer-Texto (Ruta-Absoluta $P.Raiz $P.Real[$wc])) } catch { $doc = $null }
            if (Es-ConfigProtectora $doc) { return $true }
        }
        $carpeta = Carpeta-De $carpeta
    }
    if ($null -eq $Pub.Xml) { return $false }
    $fe = $Pub.Xml.SelectSingleNode('//system.webServer/security/requestFiltering/fileExtensions')
    if ($null -ne $fe) {
        $perm = $null
        foreach ($a in $fe.SelectNodes('add')) { if ($a.GetAttribute('fileExtension') -ieq $ext) { $perm = $a.GetAttribute('allowed') } }
        if ($perm -ieq 'false') { return $true }
        if ($fe.GetAttribute('allowUnlisted') -ieq 'false' -and $perm -ine 'true') { return $true }
    }
    $rel = Relativa-A $Fichero $W.Raiz
    $segmentos = @($rel.Split('/') | Select-Object -SkipLast 1)
    foreach ($h in $Pub.Xml.SelectNodes('//system.webServer/security/requestFiltering/hiddenSegments/add')) {
        $s = $h.GetAttribute('segment')
        if (@($segmentos | Where-Object { $_ -ieq $s }).Count -gt 0) { return $true }
    }
    return $false
}

function Esp-DatosEnWeb {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    foreach ($w in $P.Webs) {
        $core = ($w.Tipo -eq 'aspnetcore' -or $w.Tipo -eq 'blazorwasm')
        $exts = $script:ExtDatosCore
        if (-not $core) {
            $mime = @()
            foreach ($pub in $w.Publicadas) {
                if ($null -eq $pub.Xml) { continue }
                foreach ($mm in $pub.Xml.SelectNodes('//staticContent/mimeMap[@fileExtension]')) { $mime += $mm.GetAttribute('fileExtension').ToLowerInvariant() }
            }
            $exts = @($script:ExtDatos | Where-Object { $script:ExtServidasIis -contains $_ -or $mime -contains $_ -or $mime -contains '.*' })
        }
        foreach ($f in (Ficheros-Bajo $P $w.Raiz_Web)) {
            $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
            if ($exts -notcontains $ext) { continue }
            $nombre = (Nombre-De $f).ToLowerInvariant()
            if ($script:NombresPublicos -contains $nombre) { continue }
            $rel = Relativa-A $f $w.Raiz_Web
            $segs = @($rel.Split('/') | Select-Object -SkipLast 1 | ForEach-Object { $_.ToLowerInvariant() })
            if (@($segs | Where-Object { $script:SegmentosEstaticos -contains $_ }).Count -gt 0) { continue }
            if (-not $core -and -not (Es-Publicado $w $f)) { continue }
            $examinados++
            if ($core) { $hall.Add((Nuevo-Hallazgo $f 0 'Fichero de datos dentro de wwwroot: se publica tal cual')); continue }
            $sinBloquear = @()
            foreach ($pub in $w.Publicadas) { if (-not (Esta-Bloqueado $P $w $f $pub)) { $sinBloquear += (Nombre-De $pub.Fichero) } }
            if ($w.Publicadas.Count -eq 0) { $sinBloquear = @('sin Web.config') }
            if ($sinBloquear.Count -gt 0) {
                $hall.Add((Nuevo-Hallazgo $f 0 "Fichero de datos dentro de la web que IIS puede servir ($($sinBloquear -join ', '))"))
            }
            if ($hall.Count -ge $script:MaxHallazgos) { break }
        }
    }
    if ($examinados -eq 0 -and $P.Webs.Count -gt 0) { $examinados = 1 }
    return (Resultado $hall $examinados)
}

# --- Secretos ------------------------------------------------------------------------------------
# Nombres de clave o elemento que guardan un secreto (passSQL, DBPassword, ApiKey, client_secret...).
$script:ReNombreSecreto = Nuevo-Regex -Sensible '(?i:password|passwd|pwd|contrase|secret|token|api_?key|apikey|access_?key|client_?secret|private_?key|credential)|(?:^|[_\-.])(?i:pass)(?=[A-Z0-9_\-.]|$)|(?<=[A-Za-z])Pass(?=[A-Z0-9_\-.]|$)|^(?i:clave)$'
$script:ReNombreNoSecreto = Nuevo-Regex '(publickeytoken|length|largo|min|max|expir|caduc|polic|pattern|regex|label|etiqueta|texto|text$|mensaje|message|hint|placeholder|header|cabecera|url|uri|endpoint|enabled|habilit|activ|required|requerid|format|tipo|type|mode|modo|count|intentos|attempts|timeout|lifetime|duraci|days|dias|hours|horas|reset|recuper|olvid|forgot|change|cambi|provider)'
$script:ReMarcador = Nuevo-Regex '^(\*+|x+|\.+|-+|_+|\?+|0+)$|^<.*>$|^\{.*\}$|^\$\{.*\}$|^\$\(.*\)$|^%.*%$|^#\{.*\}#?$|^__.*__$|^\[.*\]$|^(changeme|cambiar\w*|cambiame|poner\w*|rellenar\w*|tu_?\w*|your_?\w*|placeholder|todo|pendiente|ejemplo|example|sample|dummy|secreto|secret|password|contrase(ñ|n)a|clave|valor|value|null|none|empty|vac(i|í)o|xxx\w*)$|^(usuario|contrasena|contraseña|generar|desarrollo|user|password|clave)_'
$script:RePlantilla = Nuevo-Regex '\.(ejemplo|example|sample|template|plantilla|dist)(\.|$)|^(ejemplo|example|sample|template|plantilla)\.'
$script:ExtSecretos = @('.config', '.xml', '.json', '.settings', '.ini', '.env', '.properties', '.yml', '.yaml', '.pubxml', '.publishsettings')
$script:ReContrasenaEnCadena = Nuevo-Regex '(?:^|;)\s*(password|pwd)\s*=\s*([^;]*)'

function Es-NombreSecreto {
    param([string]$Nombre)
    if (-not $Nombre) { return $false }
    if (-not $script:ReNombreSecreto.IsMatch($Nombre)) { return $false }
    if ($script:ReNombreNoSecreto.IsMatch($Nombre)) { return $false }
    return $true
}

function Es-ValorReal {
    param([string]$Valor)
    if ($null -eq $Valor) { return $false }
    $v = $Valor.Trim()
    if ($v -eq '' -or $v -match '^(?i)(true|false)$' -or $v -match '^\d{1,6}$') { return $false }
    if ($script:ReMarcador.IsMatch($v)) { return $false }
    return $true
}

function Contrasena-EnCadena {
    param([string]$Cadena)
    if (-not $Cadena) { return $false }
    foreach ($m in $script:ReContrasenaEnCadena.Matches($Cadena)) {
        if (Es-ValorReal $m.Groups[2].Value) { return $true }
    }
    return $false
}

function Secretos-En-Xml {
    param([System.Xml.XmlDocument]$Doc, [string]$Texto, [string]$Fichero, [switch]$SoloNombres)
    $res = [System.Collections.Generic.List[object]]::new()
    # Número de aparición de cada patrón, para dar la línea del elemento repetido que toca
    $vez = @{}
    $siguiente = { param($p) if ($vez.ContainsKey($p)) { $vez[$p]++ } else { $vez[$p] = 1 }; $vez[$p] }
    foreach ($a in $Doc.SelectNodes('//add[@key]')) {
        $k = $a.GetAttribute('key')
        $pat = [regex]::Escape("key=`"$k`"")
        $n1 = & $siguiente $pat
        if (-not (Es-NombreSecreto $k)) { continue }
        if ($SoloNombres -or (Es-ValorReal $a.GetAttribute('value'))) {
            $res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto $pat $n1) "La clave «$k» tiene un valor (oculto)"))
        }
    }
    foreach ($a in $Doc.SelectNodes('//connectionStrings/add[@connectionString]')) {
        $n = $a.GetAttribute('name')
        $pat = [regex]::Escape("name=`"$n`"")
        $n1 = & $siguiente $pat
        if ($SoloNombres -or (Contrasena-EnCadena $a.GetAttribute('connectionString'))) {
            $res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto $pat $n1) "La cadena de conexión «$n» lleva la contraseña"))
        }
    }
    foreach ($e in $Doc.SelectNodes('//*[not(*)]')) {
        $n = $e.LocalName
        $txt = $e.InnerText
        $pat = "<$([regex]::Escape($n))[\s>/]"
        $n1 = & $siguiente $pat
        if (Es-NombreSecreto $n) {
            if ($SoloNombres -or (Es-ValorReal $txt)) { $res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto $pat $n1) "El elemento <$n> tiene un valor (oculto)")) }
        }
        elseif ($n -match '(?i)connection|cadena|conexion' -and ($SoloNombres -or (Contrasena-EnCadena $txt))) {
            if (-not $SoloNombres) { $res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto $pat $n1) "El elemento <$n> lleva una contraseña")) }
        }
    }
    foreach ($at in $Doc.SelectNodes('//@*')) {
        $n = $at.LocalName
        if ($n -eq 'key' -or $n -eq 'value' -or $n -eq 'connectionString') { continue }
        $pat = "\b$([regex]::Escape($n))\s*="
        $n1 = & $siguiente $pat
        if (-not (Es-NombreSecreto $n)) { continue }
        if ($SoloNombres -or (Es-ValorReal $at.Value)) {
            $el = $at.OwnerElement.LocalName
            $res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto $pat $n1) "El atributo $n de <$el> tiene un valor (oculto)"))
        }
    }
    foreach ($mk in $Doc.SelectNodes('//machineKey')) {
        $vk = $mk.GetAttribute('validationKey'); $dk = $mk.GetAttribute('decryptionKey')
        if (($vk -and $vk -notmatch '(?i)^AutoGenerate') -or ($dk -and $dk -notmatch '(?i)^AutoGenerate')) {
            if ($SoloNombres -or (Es-ValorReal $vk) -or (Es-ValorReal $dk)) { $res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto '<machineKey') 'machineKey con sus claves dentro del fichero')) }
        }
    }
    return , $res
}

function Secretos-En-Json {
    param($Objeto, [string]$Texto, [string]$Fichero, $Res, [switch]$SoloNombres)
    if ($null -eq $Objeto) { return }
    if ($Objeto -is [System.Management.Automation.PSCustomObject]) {
        foreach ($pr in $Objeto.PSObject.Properties) {
            $v = $pr.Value
            if ($v -is [string]) {
                if ((Es-NombreSecreto $pr.Name) -and ($SoloNombres -or (Es-ValorReal $v))) {
                    $Res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto "`"$([regex]::Escape($pr.Name))`"\s*:") "«$($pr.Name)» tiene un valor (oculto)"))
                }
                elseif (-not $SoloNombres -and (Contrasena-EnCadena $v)) {
                    $Res.Add((Nuevo-Hallazgo $Fichero (Linea-De $Texto "`"$([regex]::Escape($pr.Name))`"\s*:") "«$($pr.Name)» lleva una contraseña en la cadena de conexión"))
                }
            }
            else { Secretos-En-Json $v $Texto $Fichero $Res -SoloNombres:$SoloNombres }
        }
    }
    elseif ($Objeto -is [System.Array]) { foreach ($x in $Objeto) { Secretos-En-Json $x $Texto $Fichero $Res -SoloNombres:$SoloNombres } }
}

function Secretos-En-Fichero {
    param($P, [string]$Fichero, [switch]$SoloNombres)
    $res = [System.Collections.Generic.List[object]]::new()
    $texto = Texto-De $P $Fichero
    if ($null -eq $texto) { return , $res }
    $ext = [System.IO.Path]::GetExtension($Fichero).ToLowerInvariant()
    $nombre = (Nombre-De $Fichero).ToLowerInvariant()
    if ($ext -in '.config', '.xml', '.settings', '.pubxml', '.publishsettings') {
        try { $doc = Cargar-Xml $texto } catch { return , $res }
        foreach ($h in (Secretos-En-Xml $doc $texto $Fichero -SoloNombres:$SoloNombres)) { $res.Add($h) }
    }
    elseif ($ext -eq '.json') {
        $obj = $null
        try { $obj = ConvertFrom-Json -InputObject $texto } catch { return , $res }
        Secretos-En-Json $obj $texto $Fichero $res -SoloNombres:$SoloNombres
    }
    else {
        $l = $texto -split "\r?\n"
        for ($i = 0; $i -lt $l.Count; $i++) {
            if ($l[$i] -match '^\s*[#;]' -or $l[$i] -notmatch '^\s*([\w.\-]+)\s*[:=]\s*(.*)$') { continue }
            $k = $Matches[1]; $v = $Matches[2].Trim().Trim('"', "'")
            if ((Es-NombreSecreto $k) -and ($SoloNombres -or (Es-ValorReal $v))) { $res.Add((Nuevo-Hallazgo $Fichero ($i + 1) "«$k» tiene un valor (oculto)")) }
        }
    }
    return , $res
}

function Es-FicheroDeSecretos {
    param([string]$Fichero)
    $n = (Nombre-De $Fichero).ToLowerInvariant()
    if ($n -eq 'packages.config' -or $n -like '*.licx') { return $false }
    if ($n -like '.env*') { return $true }
    return ($script:ExtSecretos -contains [System.IO.Path]::GetExtension($n))
}

function Esp-SecretosConfig {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    foreach ($f in $P.Ficheros) {
        if (-not (Es-FicheroDeSecretos $f)) { continue }
        if ($script:RePlantilla.IsMatch((Nombre-De $f))) { continue }
        if ($P.EsGit -and -not $P.Seguidos.Contains($f)) { continue }
        $examinados++
        foreach ($h in (Secretos-En-Fichero $P $f)) {
            if ($P.EsGit) { $h.Mensaje = "$($h.Mensaje) y el fichero está en git" }
            $hall.Add($h)
            if ($hall.Count -ge $script:MaxHallazgos) { break }
        }
        if ($hall.Count -ge $script:MaxHallazgos) { break }
    }
    return (Resultado $hall $examinados)
}

# Plantilla (X.ejemplo.config) → fichero real (X.config) que irá con credenciales en la web.
function Nombre-Real {
    param([string]$Nombre)
    $r = [regex]::Replace($Nombre, '(?i)\.(ejemplo|example|sample|template|plantilla|dist)(?=\.|$)', '')
    $r = [regex]::Replace($r, '(?i)^(ejemplo|example|sample|template|plantilla)\.', '')
    return $r
}

function Esp-SecretosEnWeb {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    foreach ($w in (Webs-Framework $P)) {
        $plantillas = @(Ficheros-Bajo $P $w.Raiz | Where-Object { $script:RePlantilla.IsMatch((Nombre-De $_)) -and (Es-FicheroDeSecretos $_) })
        if ($plantillas.Count -eq 0) { continue }
        $codigo = @(Ficheros-Bajo $P $w.Raiz | Where-Object { $_ -match '(?i)\.(vb|cs)$' })
        foreach ($t in $plantillas) {
            if ((Secretos-En-Fichero $P $t -SoloNombres).Count -eq 0) { continue }
            $real = Nombre-Real (Nombre-De $t)
            $examinados++
            # ¿Lo carga la configuración publicada como sección (configSource / file)?
            $seccion = $null
            foreach ($pub in $w.Publicadas) {
                if ($null -eq $pub.Xml) { continue }
                foreach ($at in $pub.Xml.SelectNodes('//@configSource|//appSettings/@file')) {
                    if ((Nombre-De ($at.Value.Replace('\', '/'))) -ieq $real) {
                        $seccion = @{ Fichero = $pub.Fichero; Linea = (Linea-De $pub.Texto ([regex]::Escape($at.Value))) }
                    }
                }
                if ($null -ne $seccion) { break }
            }
            # ¿Lo lee el código de la carpeta de la web?
            $leido = $null
            $reReal = Nuevo-Regex "[""/\\~]$([regex]::Escape($real))"""
            foreach ($f in $codigo) {
                $lin = Lineas-De $P $f
                if ($null -eq $lin) { continue }
                $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
                for ($i = 0; $i -lt $lin.Count; $i++) {
                    if (Es-Comentario $lin[$i] $ext) { continue }
                    if ($reReal.IsMatch($lin[$i]) -and $script:ReRaizWeb.IsMatch($lin[$i])) { $leido = @{ Fichero = $f; Linea = ($i + 1); Fragmento = (Fragmento $lin[$i]) }; break }
                }
                if ($null -ne $leido) { break }
            }
            if ($null -ne $leido) {
                $hall.Add((Nuevo-Hallazgo $leido.Fichero $leido.Linea "Lee «$real» (credenciales en claro, plantilla $(Nombre-De $t)) de la carpeta de la web; no se puede cifrar con aspnet_regiis: hay que sacarlo de la web o usar una bóveda" $leido.Fragmento))
            }
            elseif ($null -ne $seccion) {
                $hall.Add((Nuevo-Hallazgo $seccion.Fichero $seccion.Linea "«$real» (plantilla $(Nombre-De $t)) va con credenciales dentro de la web: comprobar en el servidor que está cifrado (aspnet_regiis -pef) o pasar a una bóveda" '' 'P'))
            }
        }
    }
    return (Resultado $hall $examinados)
}

# --- Puntos de entrada huérfanos y código compilado sin página -------------------------------------
$script:ExtReferencias = @('.aspx', '.ascx', '.master', '.js', '.ts', '.html', '.htm', '.vb', '.cs', '.config', '.sitemap', '.cshtml', '.vbhtml', '.json', '.xml')

function Esp-Huerfanos {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    foreach ($w in (Webs-Framework $P)) {
        $bajo = @(Ficheros-Bajo $P $w.Raiz)
        $entradas = @($bajo | Where-Object { $_ -match '(?i)\.(ashx|asmx|svc)$' })
        if ($entradas.Count -eq 0) { continue }
        $textos = @($bajo | Where-Object { $script:ExtReferencias -contains [System.IO.Path]::GetExtension($_).ToLowerInvariant() })
        foreach ($e in $entradas) {
            $examinados++
            $nombre = Nombre-De $e
            $usado = $false
            foreach ($t in $textos) {
                if ((Nombre-De $t).StartsWith($nombre, [System.StringComparison]::OrdinalIgnoreCase)) { continue }
                $txt = Texto-De $P $t
                if ($txt -and $txt.IndexOf($nombre, [System.StringComparison]::OrdinalIgnoreCase) -ge 0) { $usado = $true; break }
            }
            if (-not $usado) { $hall.Add((Nuevo-Hallazgo $e 0 'No lo usa ninguna página, script ni configuración: si sobra, hay que quitarlo')) }
        }
    }
    return (Resultado $hall $examinados)
}

function Esp-CompiladoSinPagina {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    $conjunto = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $P.Ficheros) { [void]$conjunto.Add($f) }
    $re = Nuevo-Regex '<Compile\s+Include="([^"]+\.(aspx|ashx|asmx|ascx|master|svc))\.(vb|cs)"'
    foreach ($pr in $P.Proyectos) {
        $lin = Lineas-De $P $pr.Fichero
        if ($null -eq $lin) { continue }
        for ($i = 0; $i -lt $lin.Count; $i++) {
            $m = $re.Match($lin[$i])
            if (-not $m.Success) { continue }
            $examinados++
            $pagina = [System.Uri]::UnescapeDataString($m.Groups[1].Value).Replace('\', '/')
            $rel = if ($pr.Carpeta -eq '') { $pagina } else { "$($pr.Carpeta)/$pagina" }
            if (-not $conjunto.Contains($rel)) {
                $hall.Add((Nuevo-Hallazgo $pr.Fichero ($i + 1) "Se compila el código de «$pagina» pero la página no está: el código queda dentro de la DLL" (Fragmento $lin[$i])))
            }
        }
    }
    return (Resultado $hall $examinados)
}

# --- Consultas SQL con valores pegados al texto (SEG-00007) ---------------------------------------
# Por cada literal de texto seguido de «&» o «+», mira cómo acaba: si acaba en comilla o en un
# operador (=, <>, LIKE, IN (...), lo que viene detrás es un valor pegado a la consulta. Es seguro si
# es un literal, una constante o un Enum del proyecto, una conversión numérica, un parámetro
# (función con «param» en el nombre) o una función del proyecto que escapa las comillas; una
# función de comillas que no escapa es segura solo si lo que recibe lo es. Lo demás, hallazgo.
# También mira las cadenas interpoladas ($"...{x}...") y String.Format.
$script:ReContextoSql = Nuevo-Regex '(\b\w*(sql|query|consulta|select|cmdtext|commandtext)\w*\s*(&=|\+=|=)|"[^"]*\b(select\b[^"]*\bfrom|insert\s+into|update\s+\S+\s+set|delete\s+from|where|order\s+by|group\s+by|join|values)\b|\.(DoQuery|ExecuteQuery|ExecuteSqlRaw|FromSqlRaw|SqlQuery)\s*\()'
$script:ReNeutro = Nuevo-Regex '^(vbCrLf|vbNewLine|vbLf|vbCr|vbTab|vbNullString|vbNullChar|Environment\.NewLine|ControlChars\.\w+|String\.Empty|Nothing|null|True|False|DBNull\.Value)$'
$script:ReConversion = Nuevo-Regex '^(CInt|CLng|CShort|CByte|CDbl|CDec|CSng|CBool|CDate|CUInt|CULng|Convert\.To(Int16|Int32|Int64|UInt16|UInt32|UInt64|Decimal|Double|Single|Byte|Boolean|DateTime)|(System\.)?(Integer|Long|Short|Decimal|Double|Single|Byte|Int16|Int32|Int64|int|long|short|decimal|double|float|DateTime|Date|Guid)\.Parse)$'
$script:ReEscapaComillas = Nuevo-Regex 'Replace\s*\(\s*(?:[^,()]+,\s*)?(?:"''"|ChrW?\(39\)|''''''|"\\''")\s*,\s*(?:"''''"|"\\''\\''")'
$script:InfoSql = $null

# Carpeta del proyecto .NET al que pertenece un fichero ('' si ninguno).
function Carpeta-Proyecto {
    param([string]$Fichero, $Carpetas)
    foreach ($c in $Carpetas) { if ($c -eq '' -or (Esta-Dentro $Fichero $c)) { return $c } }
    return ''
}

# Constantes, miembros de Enum y funciones que escapan comillas, por proyecto.
function Info-Sql {
    param($P)
    if ($null -ne $script:InfoSql -and $script:InfoSql.Raiz -eq $P.Raiz) { return $script:InfoSql }
    $carpetas = @(@($P.Proyectos | ForEach-Object { $_.Carpeta }) + @('') | Select-Object -Unique | Sort-Object { $_.Length } -Descending)
    $info = @{}
    $reConstVb = Nuevo-Regex '^\s*(?:(?:Public|Private|Friend|Protected|Shared|Shadows|Overloads)\s+)*Const\s+(\w+)'
    $reConstCs = Nuevo-Regex '\bconst\s+[\w.<>\[\]?]+\s+(\w+)\s*='
    $reEnumVb = New-Object System.Text.RegularExpressions.Regex('(?ims)^\s*(?:(?:Public|Private|Friend|Protected)\s+)*Enum\s+(\w+)[^\r\n]*$(.*?)^\s*End\s+Enum', [System.Text.RegularExpressions.RegexOptions]::None, $script:TiempoRegex)
    $reEnumCs = New-Object System.Text.RegularExpressions.Regex('(?s)\benum\s+(\w+)[^{;]*\{(.*?)\}', [System.Text.RegularExpressions.RegexOptions]::None, $script:TiempoRegex)
    $reFuncVb = New-Object System.Text.RegularExpressions.Regex('(?ims)^\s*(?:(?:Public|Private|Friend|Protected|Shared|Overridable|Overrides|Overloads|Shadows|Static|NotOverridable)\s+)*Function\s+(\w+)\s*\((.*?)^\s*End\s+Function', [System.Text.RegularExpressions.RegexOptions]::None, $script:TiempoRegex)
    $reFuncCs = New-Object System.Text.RegularExpressions.Regex('(?s)\bstring\s+(\w+)\s*\([^)]*\)\s*(?:=>(.*?);|\{(.*?)\n\s*\})', [System.Text.RegularExpressions.RegexOptions]::None, $script:TiempoRegex)
    foreach ($f in $P.Ficheros) {
        if ($f -notmatch '(?i)\.(vb|cs)$') { continue }
        $c = Carpeta-Proyecto $f $carpetas
        if (-not $info.ContainsKey($c)) {
            $info[$c] = @{
                Constantes = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
                Escapan    = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            }
        }
        $i = $info[$c]
        $t = Texto-De $P $f
        if (-not $t) { continue }
        $esVb = $f -match '(?i)\.vb$'
        if ($esVb) {
            foreach ($l in (Lineas-De $P $f)) { $m = $reConstVb.Match($l); if ($m.Success) { [void]$i.Constantes.Add($m.Groups[1].Value) } }
            foreach ($m in $reEnumVb.Matches($t)) {
                $en = $m.Groups[1].Value
                foreach ($l in ($m.Groups[2].Value -split "\r?\n")) {
                    if ($l -match '^\s*(\w+)\s*(=.*)?$' -and $Matches[1] -notmatch '^(?i)(rem)$') { [void]$i.Constantes.Add("$en.$($Matches[1])"); [void]$i.Constantes.Add($Matches[1]) }
                }
            }
            foreach ($m in $reFuncVb.Matches($t)) { if ($script:ReEscapaComillas.IsMatch($m.Groups[2].Value)) { [void]$i.Escapan.Add($m.Groups[1].Value) } }
        }
        else {
            foreach ($m in $reConstCs.Matches($t)) { [void]$i.Constantes.Add($m.Groups[1].Value) }
            foreach ($m in $reEnumCs.Matches($t)) {
                $en = $m.Groups[1].Value
                foreach ($x in ($m.Groups[2].Value -split ',')) {
                    if ($x -match '^\s*(?:\[[^\]]*\]\s*)?(\w+)') { [void]$i.Constantes.Add("$en.$($Matches[1])"); [void]$i.Constantes.Add($Matches[1]) }
                }
            }
            foreach ($m in $reFuncCs.Matches($t)) {
                $cuerpo = "$($m.Groups[2].Value)$($m.Groups[3].Value)"
                if ($script:ReEscapaComillas.IsMatch($cuerpo)) { [void]$i.Escapan.Add($m.Groups[1].Value) }
            }
        }
    }
    $script:InfoSql = @{ Raiz = $P.Raiz; Carpetas = $carpetas; Info = $info }
    return $script:InfoSql
}

# Fin de un literal de texto que empieza en $I (en la comilla de apertura). Devuelve el índice de
# la comilla de cierre (o el final de la línea).
function Fin-Literal {
    param([string]$L, [int]$I, [bool]$EsVb, [bool]$Literal)
    $j = $I + 1
    while ($j -lt $L.Length) {
        $ch = $L[$j]
        if (-not $EsVb -and -not $Literal -and $ch -eq '\') { $j += 2; continue }
        if ($ch -eq '"') {
            if (($EsVb -or $Literal) -and $j + 1 -lt $L.Length -and $L[$j + 1] -eq '"') { $j += 2; continue }
            return $j
        }
        $j++
    }
    return $L.Length - 1
}

# Literales de texto de una línea, en orden: @{ Ini; Fin; Contenido; Interpolado; Huecos }.
# Para de leer en un comentario.
function Literales-Linea {
    param([string]$L, [bool]$EsVb)
    $res = [System.Collections.Generic.List[object]]::new()
    $i = 0
    while ($i -lt $L.Length) {
        $ch = $L[$i]
        if ($EsVb -and $ch -eq "'") { break }
        if (-not $EsVb -and $ch -eq '/' -and $i + 1 -lt $L.Length -and $L[$i + 1] -eq '/') { break }
        if (-not $EsVb -and $ch -eq "'") {
            # carácter de C#: 'x' o '\''
            $k = $L.IndexOf("'", $i + 1 + $(if ($i + 1 -lt $L.Length -and $L[$i + 1] -eq '\') { 1 } else { 0 }))
            if ($k -lt 0) { break }
            $i = $k + 1; continue
        }
        if ($ch -eq '"') {
            $ini = $i
            $interp = $false; $verbatim = $false
            $p = $i - 1
            while ($p -ge 0 -and ($L[$p] -eq '$' -or $L[$p] -eq '@')) { if ($L[$p] -eq '$') { $interp = $true } else { $verbatim = $true }; $p-- }
            $fin = Fin-Literal $L $i $EsVb $verbatim
            $contenido = if ($fin -gt $i) { $L.Substring($i + 1, $fin - $i - 1) } else { '' }
            $huecos = @()
            if ($interp) {
                # huecos {expr}; «{{» es una llave literal
                $k = 0; $antes = ''
                while ($k -lt $contenido.Length) {
                    if ($contenido[$k] -eq '{' -and $k + 1 -lt $contenido.Length -and $contenido[$k + 1] -eq '{') { $antes += '{'; $k += 2; continue }
                    if ($contenido[$k] -eq '{') {
                        $prof = 1; $e = $k + 1
                        while ($e -lt $contenido.Length -and $prof -gt 0) { if ($contenido[$e] -eq '{') { $prof++ } elseif ($contenido[$e] -eq '}') { $prof-- }; $e++ }
                        $huecos += , @{ Antes = $antes; Expr = $contenido.Substring($k + 1, [Math]::Max(0, $e - $k - 2)) }
                        $antes = ''; $k = $e; continue
                    }
                    $antes += $contenido[$k]; $k++
                }
            }
            $res.Add(@{ Ini = $ini; Fin = $fin; Contenido = $contenido; Interpolado = $interp; Huecos = $huecos })
            $i = $fin + 1; continue
        }
        $i++
    }
    return , $res
}

# Operando que empieza en $I: hasta el siguiente «&», «+», «,» o «)» de su mismo nivel.
function Leer-Operando {
    param([string]$L, [int]$I, [bool]$EsVb)
    $prof = 0; $j = $I
    while ($j -lt $L.Length) {
        $ch = $L[$j]
        if ($ch -eq '"') {
            $verb = ($j -gt 0 -and $L[$j - 1] -eq '@')
            $j = (Fin-Literal $L $j $EsVb $verb) + 1; continue
        }
        if ($EsVb -and $ch -eq "'") { break }
        if (-not $EsVb -and $ch -eq '/' -and $j + 1 -lt $L.Length -and $L[$j + 1] -eq '/') { break }
        if ($ch -eq '(' -or $ch -eq '[' -or $ch -eq '{') { $prof++ }
        elseif ($ch -eq ')' -or $ch -eq ']' -or $ch -eq '}') { if ($prof -eq 0) { break }; $prof-- }
        elseif ($prof -eq 0 -and ($ch -eq '&' -or $ch -eq '+' -or $ch -eq ',' -or $ch -eq ';')) { break }
        elseif ($prof -eq 0 -and -not $EsVb -and $ch -eq '?' -and $j + 1 -lt $L.Length -and $L[$j + 1] -ne '.' -and $L[$j + 1] -ne '?') { break }
        $j++
    }
    return $L.Substring($I, $j - $I).Trim()
}

# Argumentos de nivel superior de una lista «a, b(c, d), "e,f"».
function Partir-Argumentos {
    param([string]$Texto, [bool]$EsVb)
    $res = @(); $prof = 0; $ini = 0; $j = 0
    while ($j -lt $Texto.Length) {
        $ch = $Texto[$j]
        if ($ch -eq '"') { $j = (Fin-Literal $Texto $j $EsVb ($j -gt 0 -and $Texto[$j - 1] -eq '@')) + 1; continue }
        if ($ch -eq '(' -or $ch -eq '[' -or $ch -eq '{') { $prof++ }
        elseif ($ch -eq ')' -or $ch -eq ']' -or $ch -eq '}') { $prof-- }
        elseif ($ch -eq ',' -and $prof -eq 0) { $res += $Texto.Substring($ini, $j - $ini).Trim(); $ini = $j + 1 }
        $j++
    }
    if ($Texto.Trim() -ne '') { $res += $Texto.Substring($ini).Trim() }
    return , $res
}

# ¿Es seguro pegar este operando al texto de una consulta?
function Operando-Seguro {
    param([string]$Expr, $Info, [bool]$EsVb, [int]$Nivel = 0)
    $e = $Expr.Trim()
    if ($Nivel -gt 6) { return $false }
    while ($e.Length -ge 2 -and $e[0] -eq '(' -and $e[$e.Length - 1] -eq ')') {
        $dentro = $e.Substring(1, $e.Length - 2)
        $prof = 0; $ok = $true
        foreach ($ch in $dentro.ToCharArray()) { if ($ch -eq '(') { $prof++ } elseif ($ch -eq ')') { $prof--; if ($prof -lt 0) { $ok = $false; break } } }
        if (-not $ok -or $prof -ne 0) { break }
        $e = $dentro.Trim()
    }
    if ($e -eq '') { return $true }
    if ($e[0] -eq '"' -or $e.StartsWith('$"') -or $e.StartsWith('@"')) {
        $fin = Fin-Literal $e ($e.IndexOf('"')) $EsVb ($e.StartsWith('@"'))
        $resto = $e.Substring($fin + 1).Trim()
        if ($resto -eq '' -or $resto -match '^\.(ToUpper|ToLower|Trim)\w*\(\)$') { return -not $e.StartsWith('$"') -or (Literales-Linea $e $EsVb)[0].Huecos.Count -eq 0 }
        return $false
    }
    if ($e -match '^-?\d+(\.\d+)?[DFLRSIUM]?$' -or $e -match "^'.'$") { return $true }
    if ($script:ReNeutro.IsMatch($e)) { return $true }
    # Llamada: nombre(args)
    if ($e -match '^(?<n>(?:Me\.|this\.|MyBase\.|base\.)?[\w.]+)\s*\((?<a>.*)\)$') {
        $n = $Matches['n']; $a = $Matches['a']
        $prof = 0; $cerrada = $true
        foreach ($ch in $a.ToCharArray()) { if ($ch -eq '(') { $prof++ } elseif ($ch -eq ')') { $prof--; if ($prof -lt 0) { $cerrada = $false; break } } }
        if ($cerrada -and $prof -eq 0) {
            $nombre = ($n -split '\.')[-1]
            if ($nombre -match '(?i)param') { return $true }
            # Codificaciones que convierten la comilla: el valor no puede cerrar el literal
            if ($nombre -match '^(?i)(UrlEncode|UrlPathEncode|EscapeDataString|HtmlEncode|HtmlAttributeEncode)$') { return $true }
            if ($script:ReConversion.IsMatch(($n -replace '^(Me|this)\.', ''))) { return $true }
            if ($null -ne $Info -and $Info.Escapan.Contains($nombre)) { return $true }
            $args1 = Partir-Argumentos $a $EsVb
            if ($nombre -match '^(?i)(If|IIf)$') {
                $ramas = if ($args1.Count -eq 3) { @($args1[1], $args1[2]) } else { $args1 }
                return (@($ramas | Where-Object { -not (Operando-Seguro $_ $Info $EsVb ($Nivel + 1)) }).Count -eq 0)
            }
            if ($nombre -match '(?i)(quote|comill)') {
                return (@($args1 | Where-Object { -not (Operando-Seguro $_ $Info $EsVb ($Nivel + 1)) }).Count -eq 0)
            }
            return $false
        }
    }
    # Nombre: constante o miembro de Enum del proyecto
    if ($e -match '^(?:Me\.|this\.)?(?<q>[A-Za-z_][\w.]*)$') {
        $q = $Matches['q']
        $ult = ($q -split '\.')[-1]
        if ($null -ne $Info -and ($Info.Constantes.Contains($q) -or $Info.Constantes.Contains($ult))) { return $true }
    }
    return $false
}

# ¿Cómo acaba el texto que va justo antes de un valor? 'comillas', 'operador' o ''.
function Cola-Sql {
    param([string]$Texto, [bool]$Lista)
    $t = $Texto.TrimEnd(' ', "`t", '%')
    if ($t.EndsWith("'")) { return 'comillas' }
    if ($t -match '(?i)(=|<>|!=|<|>|\blike|\bin\s*\()$') { return 'operador' }
    if ($Lista -and $t -match '[,(]$') { return 'operador' }
    return ''
}

function Esp-SqlConcatenado {
    param($P, $C)
    $hall = [System.Collections.Generic.List[object]]::new()
    $examinados = 0
    $info = Info-Sql $P
    $reFormat = Nuevo-Regex '\bString\.Format\s*\('
    $excluir = Globs-ARegex @(Lista-De $C 'excluir')
    foreach ($f in $P.Ficheros) {
        if ($f -notmatch '(?i)\.(vb|cs)$' -or $f -match '(?i)\.designer\.(vb|cs)$') { continue }
        if ($excluir.Count -gt 0 -and (Coincide-Alguno $excluir $f)) { continue }
        $lin = Lineas-De $P $f
        if ($null -eq $lin) { continue }
        $examinados++
        $esVb = $f -match '(?i)\.vb$'
        $ext = [System.IO.Path]::GetExtension($f).ToLowerInvariant()
        $inf = $info.Info[(Carpeta-Proyecto $f $info.Carpetas)]
        for ($n = 0; $n -lt $lin.Count; $n++) {
            $l = $lin[$n]
            if ($l.IndexOf('"') -lt 0) { continue }
            if ($l.IndexOf('&') -lt 0 -and $l.IndexOf('+') -lt 0 -and $l.IndexOf('$"') -lt 0 -and -not $reFormat.IsMatch($l)) { continue }
            if (Es-Comentario $l $ext) { continue }
            if (-not $script:ReContextoSql.IsMatch($l)) { continue }
            $lista = $l -match '(?i)\bvalues\b|\bin\s*\('
            $malos = [System.Collections.Generic.List[string]]::new()
            $tipo = ''
            $lits = Literales-Linea $l $esVb
            foreach ($lt in $lits) {
                if ($lt.Interpolado) {
                    foreach ($h in $lt.Huecos) {
                        if ((Cola-Sql $h.Antes $lista) -eq '') { continue }
                        if (-not (Operando-Seguro $h.Expr $inf $esVb)) { $malos.Add($h.Expr.Trim()); if (-not $tipo) { $tipo = 'interpolado' } }
                    }
                    continue
                }
                # ¿Lo sigue «&» o «+» (y no «&=» / «+=»)?
                $j = $lt.Fin + 1
                while ($j -lt $l.Length -and ($l[$j] -eq ' ' -or $l[$j] -eq "`t")) { $j++ }
                if ($j -ge $l.Length -or ($l[$j] -ne '&' -and $l[$j] -ne '+')) { continue }
                if ($j + 1 -lt $l.Length -and $l[$j + 1] -eq '=') { continue }
                $cola = Cola-Sql $lt.Contenido $lista
                if ($cola -eq '') { continue }
                $op = Leer-Operando $l ($j + 1) $esVb
                if (-not (Operando-Seguro $op $inf $esVb)) {
                    $malos.Add($op)
                    if (-not $tipo) { $tipo = if ($cola -eq 'comillas') { 'entre comillas' } else { 'tras un operador' } }
                }
            }
            # String.Format("... = '{0}'", x)
            foreach ($m in $reFormat.Matches($l)) {
                $ini = $m.Index + $m.Length
                $prof = 1; $k = $ini
                while ($k -lt $l.Length -and $prof -gt 0) {
                    if ($l[$k] -eq '"') { $k = (Fin-Literal $l $k $esVb $false) + 1; continue }
                    if ($l[$k] -eq '(') { $prof++ } elseif ($l[$k] -eq ')') { $prof-- }
                    $k++
                }
                $args1 = Partir-Argumentos $l.Substring($ini, [Math]::Max(0, $k - $ini - 1)) $esVb
                if ($args1.Count -lt 2 -or -not $args1[0].StartsWith('"')) { continue }
                $formato = $args1[0].Substring(1, [Math]::Max(0, $args1[0].Length - 2))
                foreach ($ph in [regex]::Matches($formato, '\{(\d+)[^}]*\}')) {
                    if ((Cola-Sql $formato.Substring(0, $ph.Index) $lista) -eq '') { continue }
                    $idx = [int]$ph.Groups[1].Value + 1
                    if ($idx -lt $args1.Count -and -not (Operando-Seguro $args1[$idx] $inf $esVb)) {
                        $malos.Add($args1[$idx]); if (-not $tipo) { $tipo = 'con String.Format' }
                    }
                }
            }
            if ($malos.Count -eq 0) { continue }
            $nombres = @($malos | Select-Object -Unique | ForEach-Object { if ($_.Length -gt 60) { $_.Substring(0, 59) + '…' } else { $_ } })
            $lista2 = ($nombres | Select-Object -First 3) -join ', '
            if ($nombres.Count -gt 3) { $lista2 += " y $($nombres.Count - 3) más" }
            $hall.Add((Nuevo-Hallazgo $f ($n + 1) "Valor pegado $tipo en el texto de la consulta: $lista2" (Fragmento $l)))
            if ($hall.Count -ge $script:MaxHallazgos) { break }
        }
        if ($hall.Count -ge $script:MaxHallazgos) { break }
    }
    return (Resultado $hall $examinados)
}
