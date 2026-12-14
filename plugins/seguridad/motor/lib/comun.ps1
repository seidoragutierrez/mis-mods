# Utilidades comunes del motor de seguridad.
# Compatible con Windows PowerShell 5.1 y PowerShell 7. Los .ps1 llevan BOM UTF-8 para que
# PowerShell 5.1 lea bien las tildes.

$script:Utf8SinBom = New-Object System.Text.UTF8Encoding($false)
$script:Utf8Estricto = New-Object System.Text.UTF8Encoding($false, $true)
$script:Latin1 = [System.Text.Encoding]::GetEncoding(28591)
$script:TiempoRegex = [TimeSpan]::FromSeconds(2)
$script:TamanoMaximo = 5MB

# Texto de un fichero en cualquier codificación habitual, sin BOM. $null si es binario o enorme.
function Leer-Texto {
    param([string]$Ruta)
    $info = New-Object System.IO.FileInfo($Ruta)
    if (-not $info.Exists -or $info.Length -gt $script:TamanoMaximo) { return $null }
    $b = [System.IO.File]::ReadAllBytes($Ruta)
    $n = $b.Length
    if ($n -ge 3 -and $b[0] -eq 0xEF -and $b[1] -eq 0xBB -and $b[2] -eq 0xBF) { return $script:Utf8SinBom.GetString($b, 3, $n - 3) }
    if ($n -ge 2 -and $b[0] -eq 0xFF -and $b[1] -eq 0xFE) { return [System.Text.Encoding]::Unicode.GetString($b, 2, $n - 2) }
    if ($n -ge 2 -and $b[0] -eq 0xFE -and $b[1] -eq 0xFF) { return [System.Text.Encoding]::BigEndianUnicode.GetString($b, 2, $n - 2) }
    $limite = [Math]::Min($n, 8000)
    for ($i = 0; $i -lt $limite; $i++) { if ($b[$i] -eq 0) { return $null } }
    try { return $script:Utf8Estricto.GetString($b) } catch { return $script:Latin1.GetString($b) }
}

function Escribir-Texto {
    param([string]$Ruta, [string]$Texto)
    $dir = [System.IO.Path]::GetDirectoryName($Ruta)
    if ($dir -and -not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
    [System.IO.File]::WriteAllText($Ruta, $Texto, $script:Utf8SinBom)
}

function Anadir-Texto {
    param([string]$Ruta, [string]$Texto)
    $dir = [System.IO.Path]::GetDirectoryName($Ruta)
    if ($dir -and -not [System.IO.Directory]::Exists($dir)) { [void][System.IO.Directory]::CreateDirectory($dir) }
    [System.IO.File]::AppendAllText($Ruta, $Texto, $script:Utf8SinBom)
}

# Expresión regular con tiempo máximo: el motor analiza código ajeno.
function Nuevo-Regex {
    param([string]$Patron, [switch]$Sensible)
    $op = [System.Text.RegularExpressions.RegexOptions]::CultureInvariant
    if (-not $Sensible) { $op = $op -bor [System.Text.RegularExpressions.RegexOptions]::IgnoreCase }
    return New-Object System.Text.RegularExpressions.Regex($Patron, $op, $script:TiempoRegex)
}

# Una o varias expresiones (texto o lista) → lista de Regex. Vacío → lista vacía.
function Nuevos-Regex {
    param($Patrones, [switch]$Sensible)
    $lista = [System.Collections.Generic.List[System.Text.RegularExpressions.Regex]]::new()
    foreach ($p in @($Patrones)) {
        if ($null -ne $p -and [string]$p -ne '') { $lista.Add((Nuevo-Regex -Patron ([string]$p) -Sensible:$Sensible)) }
    }
    return , $lista
}

function Coincide-Alguno {
    param($Regexes, [string]$Texto)
    foreach ($r in $Regexes) { if ($r.IsMatch($Texto)) { return $true } }
    return $false
}

# Patrón de fichero (glob) → expresión regular sobre la ruta relativa con "/".
# "*.vb" se busca en cualquier carpeta; "a/*.vb" solo en a/; "**" cruza carpetas.
function Convertir-Glob {
    param([string]$Glob)
    $g = $Glob.Replace('\', '/')
    $sb = New-Object System.Text.StringBuilder
    $i = 0
    while ($i -lt $g.Length) {
        $c = $g[$i]
        if ($c -eq '*') {
            if ($i + 1 -lt $g.Length -and $g[$i + 1] -eq '*') {
                if ($i + 2 -lt $g.Length -and $g[$i + 2] -eq '/') { [void]$sb.Append('(?:.*/)?'); $i += 3; continue }
                [void]$sb.Append('.*'); $i += 2; continue
            }
            [void]$sb.Append('[^/]*')
        }
        elseif ($c -eq '?') { [void]$sb.Append('[^/]') }
        else { [void]$sb.Append([regex]::Escape([string]$c)) }
        $i++
    }
    $re = $sb.ToString()
    if (-not $g.Contains('/')) { $re = '(?:.*/)?' + $re }
    return '^' + $re + '$'
}

function Globs-ARegex {
    param($Globs)
    $l = [System.Collections.Generic.List[System.Text.RegularExpressions.Regex]]::new()
    foreach ($g in @($Globs)) { if ($g) { $l.Add((Nuevo-Regex (Convertir-Glob ([string]$g)))) } }
    return , $l
}

# Quita tildes y pasa a minúsculas: las claves de las reglas valen con o sin tildes.
function Normalizar {
    param([string]$Texto)
    if ($null -eq $Texto) { return '' }
    $d = $Texto.Normalize([System.Text.NormalizationForm]::FormD)
    $sb = New-Object System.Text.StringBuilder
    foreach ($ch in $d.ToCharArray()) {
        if ([System.Globalization.CharUnicodeInfo]::GetUnicodeCategory($ch) -ne [System.Globalization.UnicodeCategory]::NonSpacingMark) { [void]$sb.Append($ch) }
    }
    return $sb.ToString().Normalize([System.Text.NormalizationForm]::FormC).ToLowerInvariant()
}

# Nunca sale un secreto: valores tras palabras de contraseña y cadenas largas tipo clave.
$script:ReSecretoAsignado = Nuevo-Regex '((?:password|passwd|pwd|contrase(?:ñ|n)a|clave|secret\w*|token|api_?key|access_?key|client_?secret|private_?key)\s*(?:=|:=|:|=>)\s*)("[^"]*"|''[^'']*''|[^;"''\s<>,)]+)'
$script:ReAtributoSecreto = Nuevo-Regex '((?:password|passwd|pwd|secret\w*|token|api_?key|validationKey|decryptionKey)\s*=\s*")[^"]+(")'
$script:ReCadenaLarga = Nuevo-Regex '[A-Za-z0-9+/_\-]{40,}={0,2}'
function Ocultar-Secretos {
    param([string]$Texto)
    if (-not $Texto) { return $Texto }
    $t = $script:ReAtributoSecreto.Replace($Texto, '$1***$2')
    $t = $script:ReSecretoAsignado.Replace($t, '$1***')
    $t = $script:ReCadenaLarga.Replace($t, '***')
    return $t
}

# Fragmento de código para la evidencia: sin secretos, en una línea y corto.
function Fragmento {
    param([string]$Linea, [int]$Max = 160)
    if ($null -eq $Linea) { return '' }
    $t = (Ocultar-Secretos $Linea.Trim()) -replace '\s+', ' '
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max - 1) + '…' }
    return $t
}

# Campo de una línea del registro: sin tabuladores ni saltos de línea.
function Campo {
    param([string]$Texto, [int]$Max = 400)
    if ($null -eq $Texto) { return '' }
    $t = ($Texto -replace '[\t\r\n]+', ' ').Trim()
    if ($t.Length -gt $Max) { $t = $t.Substring(0, $Max - 1) + '…' }
    return $t
}

# Huella corta de una lista de textos (orden indiferente): identifica una evidencia sin números de línea.
function Huella {
    param([string[]]$Elementos)
    $orden = @($Elementos | Where-Object { $_ } | Sort-Object -Unique)
    $sha = [System.Security.Cryptography.SHA256]::Create()
    try {
        $bytes = $sha.ComputeHash($script:Utf8SinBom.GetBytes(($orden -join "`n")))
    }
    finally { $sha.Dispose() }
    return (($bytes[0..3] | ForEach-Object { $_.ToString('x2') }) -join '')
}

# JSON solo con caracteres ASCII (\uXXXX): la salida no depende de la página de códigos de la consola.
function Convertir-JsonAscii {
    param($Objeto)
    $j = ConvertTo-Json -InputObject $Objeto -Depth 12 -Compress
    return [regex]::Replace($j, '[^\x00-\x7F]', { param($m) '\u{0:x4}' -f [int][char]$m.Value })
}

# XML sin DTD ni entidades externas.
function Cargar-Xml {
    param([string]$Texto)
    $s = New-Object System.Xml.XmlReaderSettings
    $s.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $s.XmlResolver = $null
    $sr = New-Object System.IO.StringReader($Texto)
    $r = [System.Xml.XmlReader]::Create($sr, $s)
    try {
        $d = New-Object System.Xml.XmlDocument
        $d.XmlResolver = $null
        $d.Load($r)
        return $d
    }
    finally { $r.Dispose(); $sr.Dispose() }
}

# git con salida UTF-8. Devuelve @{ Codigo; Lineas }.
function Invocar-Git {
    param([string]$Dir, [string[]]$Argumentos)
    $ErrorActionPreference = 'Continue'
    $previa = $null
    try { $previa = [Console]::OutputEncoding; [Console]::OutputEncoding = $script:Utf8SinBom } catch { $previa = $null }
    $lineas = @()
    $codigo = 127
    try {
        $lineas = @(& git -C $Dir @Argumentos 2>$null)
        $codigo = $LASTEXITCODE
    }
    catch { $codigo = 127 }
    finally {
        if ($null -ne $previa) { try { [Console]::OutputEncoding = $previa } catch { } }
    }
    return @{ Codigo = $codigo; Lineas = @($lineas | ForEach-Object { [string]$_ }) }
}

# ¿Es la línea un comentario, según la extensión del fichero?
function Es-Comentario {
    param([string]$Linea, [string]$Extension)
    $t = $Linea.TrimStart()
    switch ($Extension) {
        '.vb' { return ($t.StartsWith("'") -or $t -match '^(?i)rem\s') }
        { $_ -in '.cs', '.js', '.ts', '.dart', '.java', '.cshtml', '.razor' } { return ($t.StartsWith('//') -or $t.StartsWith('/*') -or $t.StartsWith('*')) }
        { $_ -in '.config', '.xml', '.aspx', '.ascx', '.master', '.html', '.htm' } { return $t.StartsWith('<!--') }
        '.sql' { return $t.StartsWith('--') }
        { $_ -in '.ps1', '.psm1', '.yml', '.yaml', '.ini', '.env', '.properties' } { return ($t.StartsWith('#') -or $t.StartsWith(';')) }
        default { return $false }
    }
}

function Ruta-Absoluta {
    param([string]$Raiz, [string]$Relativa)
    return [System.IO.Path]::Combine($Raiz, $Relativa.Replace('/', [System.IO.Path]::DirectorySeparatorChar))
}

function Carpeta-De {
    param([string]$Relativa)
    $i = $Relativa.LastIndexOf('/')
    if ($i -lt 0) { return '' }
    return $Relativa.Substring(0, $i)
}

function Nombre-De {
    param([string]$Relativa)
    $i = $Relativa.LastIndexOf('/')
    if ($i -lt 0) { return $Relativa }
    return $Relativa.Substring($i + 1)
}

# ¿Está la ruta relativa dentro de la carpeta (relativa)? '' es la raíz.
function Esta-Dentro {
    param([string]$Relativa, [string]$Carpeta)
    if ($Carpeta -eq '') { return $true }
    return $Relativa.StartsWith($Carpeta + '/', [System.StringComparison]::OrdinalIgnoreCase)
}

function Relativa-A {
    param([string]$Relativa, [string]$Carpeta)
    if ($Carpeta -eq '') { return $Relativa }
    return $Relativa.Substring($Carpeta.Length + 1)
}
