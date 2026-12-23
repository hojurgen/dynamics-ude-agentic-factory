<#
.SYNOPSIS
  Shared helpers for X++ metadata extraction: path-safety checks, .env.local loading,
  safe XML/CDATA accessors, and bounded stdout truncation.
#>

$ErrorActionPreference = 'Stop'

$script:XsiNamespace = 'http://www.w3.org/2001/XMLSchema-instance'

function Read-DotEnvFile {
    param([string]$Path)

    $values = @{}
    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $values
    }

    foreach ($rawLine in (Get-Content -LiteralPath $Path -ErrorAction Stop)) {
        $line = $rawLine.Trim()
        if ([string]::IsNullOrWhiteSpace($line) -or $line.StartsWith('#')) {
            continue
        }
        if ($line -match '^(?:export\s+)?([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$') {
            $key = $Matches[1]
            $val = $Matches[2].Trim()
            if ($val.Length -ge 2) {
                $first = $val[0]
                $last = $val[$val.Length - 1]
                if (($first -eq '"' -and $last -eq '"') -or ($first -eq "'" -and $last -eq "'")) {
                    $val = $val.Substring(1, $val.Length - 2)
                }
            }
            $values[$key] = $val
        }
    }
    return $values
}

function Get-MergedConfigValue {
    param(
        [Parameter(Mandatory)][string]$Name,
        [Parameter(Mandatory)][hashtable]$DotEnv,
        [hashtable]$ProcessEnv
    )

    $existing = $null
    if ($null -ne $ProcessEnv) {
        if ($ProcessEnv.ContainsKey($Name)) {
            $existing = [string]$ProcessEnv[$Name]
        }
    } else {
        $existing = [System.Environment]::GetEnvironmentVariable($Name)
    }

    if (-not [string]::IsNullOrWhiteSpace($existing)) {
        return $existing.Trim()
    }
    if ($DotEnv.ContainsKey($Name) -and -not [string]::IsNullOrWhiteSpace([string]$DotEnv[$Name])) {
        return ([string]$DotEnv[$Name]).Trim()
    }
    return ''
}

function Test-PathEqualOrInside {
    param(
        [Parameter(Mandatory)][string]$CandidatePath,
        [Parameter(Mandatory)][string]$ParentPath
    )

    $candidateFull = [System.IO.Path]::GetFullPath($CandidatePath).TrimEnd('\', '/')
    $parentFull = [System.IO.Path]::GetFullPath($ParentPath).TrimEnd('\', '/')
    if ([string]::Equals($candidateFull, $parentFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }
    $prefix = $parentFull + [System.IO.Path]::DirectorySeparatorChar
    return $candidateFull.StartsWith($prefix, [System.StringComparison]::OrdinalIgnoreCase)
}

function Test-SafeSegment {
    param(
        [Parameter(Mandatory)][string]$Value,
        [Parameter(Mandatory)][string]$ParameterName,
        [switch]$AllowPathSeparators
    )

    if ([string]::IsNullOrWhiteSpace($Value)) {
        throw "$ParameterName must not be empty."
    }
    if ($Value.IndexOf([char]0) -ge 0) {
        throw "$ParameterName contains an invalid null character."
    }
    if ($Value -match '(^|[\\/])\.\.([\\/]|$)' -or $Value.Contains('..')) {
        throw "Path traversal ('..') is not allowed in $ParameterName ('$Value')."
    }
    if (-not $AllowPathSeparators -and ($Value.IndexOf('\') -ge 0 -or $Value.IndexOf('/') -ge 0 -or $Value.IndexOf(':') -ge 0)) {
        throw "$ParameterName must be a simple folder name without path separators: '$Value'."
    }
}

function Get-RelativePathFromRoot {
    param(
        [Parameter(Mandatory)][string]$FullPath,
        [Parameter(Mandatory)][string]$RootPath
    )

    $full = [System.IO.Path]::GetFullPath($FullPath)
    $root = [System.IO.Path]::GetFullPath($RootPath).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
    if ($full.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $full.Substring($root.Length)
    }
    return $full
}

function Read-XmlDocumentSafe {
    param([Parameter(Mandatory)][string]$Path)

    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.IgnoreComments = $true

    $doc = [System.Xml.XmlDocument]::new()
    $reader = [System.Xml.XmlReader]::Create($Path, $settings)
    try {
        $doc.Load($reader)
    } finally {
        $reader.Close()
    }
    return $doc
}

function Get-XmlChildElement {
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Parent,
        [Parameter(Mandatory)][string]$LocalName
    )

    foreach ($child in $Parent.ChildNodes) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element -and $child.LocalName -eq $LocalName) {
            return $child
        }
    }
    return $null
}

function Get-XmlChildElements {
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Parent,
        [string]$LocalName
    )

    $items = [System.Collections.Generic.List[System.Xml.XmlElement]]::new()
    foreach ($child in $Parent.ChildNodes) {
        if ($child.NodeType -eq [System.Xml.XmlNodeType]::Element) {
            if ([string]::IsNullOrEmpty($LocalName) -or $child.LocalName -eq $LocalName) {
                $items.Add([System.Xml.XmlElement]$child)
            }
        }
    }
    return $items
}

function Get-XmlChildText {
    param(
        [Parameter(Mandatory)][System.Xml.XmlNode]$Parent,
        [Parameter(Mandatory)][string]$LocalName
    )

    $el = Get-XmlChildElement -Parent $Parent -LocalName $LocalName
    if ($null -eq $el) { return '' }
    return $el.InnerText.Trim()
}

function Get-XmlXsiType {
    param([Parameter(Mandatory)][System.Xml.XmlElement]$Element)

    $t = $Element.GetAttribute('type', $script:XsiNamespace)
    if (-not [string]::IsNullOrWhiteSpace($t)) { return $t }
    return ''
}

function Get-FileLineCountFast {
    param([Parameter(Mandatory)][string]$Path)

    $count = 0
    $sr = [System.IO.StreamReader]::new($Path)
    try {
        while ($null -ne $sr.ReadLine()) {
            $count++
        }
    } finally {
        $sr.Dispose()
    }
    return $count
}

function Format-BoundedOutput {
    param(
        [AllowEmptyCollection()][string[]]$Lines,
        [int]$MaxLines = 150,
        [int]$MaxBytes = 12288
    )

    if ($MaxLines -lt 1) { throw '-MaxLines must be >= 1.' }
    if ($MaxBytes -lt 128) { throw '-MaxBytes must be >= 128.' }

    $arr = if ($null -eq $Lines) { @() } else { @($Lines) }
    $total = $arr.Count
    if ($total -eq 0) { return @() }

    $utf8 = [System.Text.Encoding]::UTF8
    $nlBytes = $utf8.GetByteCount([Environment]::NewLine)

    $totalBytes = 0
    for ($i = 0; $i -lt $total; $i++) {
        $totalBytes += $utf8.GetByteCount($arr[$i])
        if ($i -lt ($total - 1)) { $totalBytes += $nlBytes }
    }

    if ($total -le $MaxLines -and $totalBytes -le $MaxBytes) {
        return $arr
    }

    $suggestedMaxLines = [math]::Min(600, [math]::Max($MaxLines * 2, $total))
    $sampleFooter = "Truncated: showing $total of $total lines ($MaxBytes bytes) - re-run with -Filter or -MaxLines $suggestedMaxLines."
    $footerReserve = $utf8.GetByteCount($sampleFooter) + $nlBytes + 8

    $kept = [System.Collections.Generic.List[string]]::new()
    $usedBytes = 0
    $contentLineCap = [math]::Max(0, $MaxLines - 1)

    for ($i = 0; $i -lt $total -and $kept.Count -lt $contentLineCap; $i++) {
        $lineBytes = $utf8.GetByteCount($arr[$i])
        $sep = if ($kept.Count -gt 0) { $nlBytes } else { 0 }
        if (($usedBytes + $sep + $lineBytes + $footerReserve) -gt $MaxBytes) {
            break
        }
        $kept.Add($arr[$i])
        $usedBytes += $sep + $lineBytes
    }

    $shown = $kept.Count
    $sepForFooter = if ($shown -gt 0) { $nlBytes } else { 0 }
    $draftFooter = "Truncated: showing $shown of $total lines ($totalBytes bytes) - re-run with -Filter or -MaxLines $suggestedMaxLines."
    $emittedBytes = $usedBytes + $sepForFooter + $utf8.GetByteCount($draftFooter)
    $footer = "Truncated: showing $shown of $total lines ($emittedBytes bytes) - re-run with -Filter or -MaxLines $suggestedMaxLines."
    $kept.Add($footer)

    return @($kept)
}

Export-ModuleMember -Function @(
    'Read-DotEnvFile'
    'Get-MergedConfigValue'
    'Test-PathEqualOrInside'
    'Test-SafeSegment'
    'Get-RelativePathFromRoot'
    'Read-XmlDocumentSafe'
    'Get-XmlChildElement'
    'Get-XmlChildElements'
    'Get-XmlChildText'
    'Get-XmlXsiType'
    'Get-FileLineCountFast'
    'Format-BoundedOutput'
)
