<#
.SYNOPSIS
  Methods and Method extractors: companion XppMetadata signature/attribute/wrappability
  parsing, SourceXML fallback, and streaming 1-based XML line range + CDATA body lookup.
#>

$ErrorActionPreference = 'Stop'

if (-not (Get-Command -Name 'Read-XmlDocumentSafe' -ErrorAction SilentlyContinue)) {
    Import-Module -Name (Join-Path $PSScriptRoot 'Common.psm1') -DisableNameChecking
}

function Format-XppTypeDisplay {
    param(
        [string]$Type,
        [string]$TypeName
    )

    if (-not [string]::IsNullOrWhiteSpace($TypeName)) { return $TypeName }
    if (-not [string]::IsNullOrWhiteSpace($Type)) {
        switch ($Type) {
            'Container'   { return 'container' }
            'String'      { return 'str' }
            'Int32'       { return 'int' }
            'Int64'       { return 'int64' }
            'Real'        { return 'real' }
            'Date'        { return 'date' }
            'UtcDateTime' { return 'utcdatetime' }
            'Guid'        { return 'guid' }
            'AnyType'     { return 'anytype' }
            default       { return $Type }
        }
    }
    return 'void'
}

function Test-MethodWrappable {
    param([Parameter(Mandatory)][psobject]$MethodInfo)

    if ($MethodInfo.Visibility -notin @('Public', 'Protected')) {
        return $false
    }
    if ($MethodInfo.IsDelegate) {
        return $false
    }
    if ($null -ne $MethodInfo.WrappableExplicit) {
        return [bool]$MethodInfo.WrappableExplicit
    }
    if ($MethodInfo.IsFinal) {
        return $false
    }
    return $true
}

function Read-MethodsFromXppMetadata {
    param([Parameter(Mandatory)][string]$XppMetadataPath)

    $doc = Read-XmlDocumentSafe -Path $XppMetadataPath
    $methodsEl = Get-XmlChildElement -Parent $doc.DocumentElement -LocalName 'Methods'
    $result = [System.Collections.Generic.List[object]]::new()
    if ($null -eq $methodsEl) { return @() }

    foreach ($m in (Get-XmlChildElements -Parent $methodsEl -LocalName 'Method')) {
        $name = Get-XmlChildText -Parent $m -LocalName 'Name'
        # In XppMetadata DataContract serialization, Private is the default enum value and omitted
        $vis = Get-XmlChildText -Parent $m -LocalName 'Visibility'
        if ([string]::IsNullOrWhiteSpace($vis)) { $vis = 'Private' }

        $isStatic = (Get-XmlChildText -Parent $m -LocalName 'IsStatic') -eq 'true'
        $isFinal = (Get-XmlChildText -Parent $m -LocalName 'IsFinal') -eq 'true'
        $isDisplay = (Get-XmlChildText -Parent $m -LocalName 'IsDisplay') -eq 'true'
        $isEdit = (Get-XmlChildText -Parent $m -LocalName 'IsEdit') -eq 'true'
        $isDelegate = (Get-XmlChildText -Parent $m -LocalName 'IsDelegate') -eq 'true'

        $retEl = Get-XmlChildElement -Parent $m -LocalName 'ReturnType'
        $retType = if ($null -ne $retEl) {
            Format-XppTypeDisplay -Type (Get-XmlChildText -Parent $retEl -LocalName 'Type') -TypeName (Get-XmlChildText -Parent $retEl -LocalName 'TypeName')
        } else { 'void' }

        $paramTexts = [System.Collections.Generic.List[string]]::new()
        $paramsEl = Get-XmlChildElement -Parent $m -LocalName 'Parameters'
        if ($null -ne $paramsEl) {
            foreach ($p in (Get-XmlChildElements -Parent $paramsEl -LocalName 'AxMethodParameter')) {
                $pType = Format-XppTypeDisplay -Type (Get-XmlChildText -Parent $p -LocalName 'Type') -TypeName (Get-XmlChildText -Parent $p -LocalName 'TypeName')
                $pName = Get-XmlChildText -Parent $p -LocalName 'Name'
                $pDef = Get-XmlChildText -Parent $p -LocalName 'DefaultValue'
                if (-not [string]::IsNullOrWhiteSpace($pDef)) {
                    $shortDef = if ($pDef.Length -gt 24) { $pDef.Substring(0, 21) + '...' } else { $pDef }
                    $paramTexts.Add("$pType $pName = $shortDef")
                } else {
                    $paramTexts.Add("$pType $pName")
                }
            }
        }

        $attrTexts = [System.Collections.Generic.List[string]]::new()
        $wrappableExplicit = $null
        $attrsEl = Get-XmlChildElement -Parent $m -LocalName 'Attributes'
        if ($null -ne $attrsEl) {
            foreach ($a in (Get-XmlChildElements -Parent $attrsEl -LocalName 'AxAttribute')) {
                $aName = Get-XmlChildText -Parent $a -LocalName 'Name'
                $aParamsEl = Get-XmlChildElement -Parent $a -LocalName 'Parameters'
                $aVals = [System.Collections.Generic.List[string]]::new()
                if ($null -ne $aParamsEl) {
                    foreach ($ap in (Get-XmlChildElements -Parent $aParamsEl -LocalName 'AxAttributeParameter')) {
                        $apType = Get-XmlChildText -Parent $ap -LocalName 'Type'
                        $apVal = Get-XmlChildText -Parent $ap -LocalName 'TypeValue'
                        if ($apType -eq 'Boolean') { $apVal = $apVal.ToLowerInvariant() }
                        if ($apVal.Length -gt 36) { $apVal = $apVal.Substring(0, 33) + '...' }
                        if (-not [string]::IsNullOrWhiteSpace($apVal)) { $aVals.Add($apVal) }
                    }
                }
                if ($aName -in @('Wrappable', 'WrappableAttribute')) {
                    if ($aVals.Count -eq 0) {
                        $wrappableExplicit = $true
                    } elseif ($aVals[0] -eq 'false') {
                        $wrappableExplicit = $false
                    } elseif ($aVals[0] -eq 'true') {
                        $wrappableExplicit = $true
                    }
                }
                if ($aVals.Count -gt 0) {
                    $attrTexts.Add("$aName($($aVals -join ', '))")
                } else {
                    $attrTexts.Add($aName)
                }
            }
        }

        $result.Add([pscustomobject]@{
            Name              = $name
            Visibility        = $vis
            IsStatic          = $isStatic
            IsFinal           = $isFinal
            IsDisplay         = $isDisplay
            IsEdit            = $isEdit
            IsDelegate        = $isDelegate
            ReturnType        = $retType
            Parameters        = ($paramTexts -join ', ')
            Attributes        = @($attrTexts)
            WrappableExplicit = $wrappableExplicit
        })
    }

    return @($result)
}

function Read-MethodsFromSourceXml {
    param([Parameter(Mandatory)][string]$SourcePath)

    $doc = Read-XmlDocumentSafe -Path $SourcePath
    $scEl = Get-XmlChildElement -Parent $doc.DocumentElement -LocalName 'SourceCode'
    if ($null -eq $scEl) { return @() }
    $methodsEl = Get-XmlChildElement -Parent $scEl -LocalName 'Methods'
    if ($null -eq $methodsEl) { return @() }

    $result = [System.Collections.Generic.List[object]]::new()
    foreach ($m in (Get-XmlChildElements -Parent $methodsEl -LocalName 'Method')) {
        $name = Get-XmlChildText -Parent $m -LocalName 'Name'
        $src = Get-XmlChildText -Parent $m -LocalName 'Source'

        $attrs = [System.Collections.Generic.List[string]]::new()
        $wrappableExplicit = $null
        $sigLine = ''

        foreach ($raw in ($src -split '\r?\n')) {
            $t = $raw.Trim()
            if ([string]::IsNullOrWhiteSpace($t) -or $t.StartsWith('//') -or $t.StartsWith('/*') -or $t.StartsWith('*')) {
                continue
            }
            if ($t.StartsWith('[') -and $t.EndsWith(']')) {
                $inner = $t.Substring(1, $t.Length - 2).Trim()
                $attrs.Add($inner)
                if ($inner -match '^(?i)Wrappable(?:Attribute)?\s*\(\s*(true|false)\s*\)$') {
                    $wrappableExplicit = ($Matches[1].ToLowerInvariant() -eq 'true')
                } elseif ($inner -match '^(?i)Wrappable(?:Attribute)?$') {
                    $wrappableExplicit = $true
                }
                continue
            }
            $sigLine = $t
            break
        }

        $vis = 'Public'
        if ($sigLine -match '\b(?i)(public|protected|private|internal)\b') {
            $rawVis = $Matches[1].ToLowerInvariant()
            $vis = $rawVis.Substring(0, 1).ToUpperInvariant() + $rawVis.Substring(1)
        }
        $isStatic = ($sigLine -match '\b(?i)static\b')
        $isFinal = ($sigLine -match '\b(?i)final\b')
        $isDisplay = ($sigLine -match '\b(?i)display\b')
        $isEdit = ($sigLine -match '\b(?i)edit\b')
        $isDelegate = ($sigLine -match '\b(?i)delegate\b')

        $retType = 'void'
        $paramStr = ''
        $escapedName = [regex]::Escape($name)
        if ($sigLine -match "(?i)([A-Za-z0-9_]+)\s+$escapedName\s*\(([^)]*)\)?") {
            $retType = $Matches[1]
            $paramStr = ($Matches[2] -replace '\s+', ' ').Trim()
        }

        $result.Add([pscustomobject]@{
            Name              = $name
            Visibility        = $vis
            IsStatic          = $isStatic
            IsFinal           = $isFinal
            IsDisplay         = $isDisplay
            IsEdit            = $isEdit
            IsDelegate        = $isDelegate
            ReturnType        = $retType
            Parameters        = $paramStr
            Attributes        = @($attrs)
            WrappableExplicit = $wrappableExplicit
        })
    }

    return @($result)
}

function Get-XppMethods {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$Filter,
        [switch]$WrappableOnly
    )

    $sourceLabel = if ($Resolved.HasXppMetadata) { 'XppMetadata' } else { 'SourceXML (XppMetadata unavailable)' }
    $allMethods = if ($Resolved.HasXppMetadata) {
        @(Read-MethodsFromXppMetadata -XppMetadataPath $Resolved.XppMetadataPath)
    } else {
        @(Read-MethodsFromSourceXml -SourcePath $Resolved.FullPath)
    }

    $filtered = [System.Collections.Generic.List[object]]::new()
    foreach ($m in $allMethods) {
        if (-not [string]::IsNullOrWhiteSpace($Filter) -and -not ($m.Name -like $Filter)) {
            continue
        }
        if ($WrappableOnly -and -not (Test-MethodWrappable -MethodInfo $m)) {
            continue
        }
        $filtered.Add($m)
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Mode: Methods ($($filtered.Count)/$($allMethods.Count))")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)] | Source: $sourceLabel")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    $flags = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($Filter)) { $flags.Add("Filter=$Filter") }
    if ($WrappableOnly) { $flags.Add('WrappableOnly=true') }
    if ($flags.Count -gt 0) {
        $lines.Add("Criteria: $($flags -join ' | ')")
    }

    foreach ($m in $filtered) {
        $mods = [System.Collections.Generic.List[string]]::new()
        if ($m.IsStatic) { $mods.Add('static') }
        if ($m.IsFinal) { $mods.Add('final') }
        if ($m.IsDisplay) { $mods.Add('display') }
        if ($m.IsEdit) { $mods.Add('edit') }
        if ($m.IsDelegate) { $mods.Add('delegate') }
        $modPrefix = if ($mods.Count -gt 0) { ($mods -join ' ') + ' ' } else { '' }
        $attrSuffix = if ($m.Attributes.Count -gt 0) { " [Attributes: $($m.Attributes -join ', ')]" } else { '' }
        $lines.Add("[$($m.Visibility)] $modPrefix$($m.ReturnType) $($m.Name)($($m.Parameters))$attrSuffix")
    }

    return @($lines)
}

function Get-XppMethodBody {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [AllowEmptyString()][string]$Member
    )

    if ([string]::IsNullOrWhiteSpace($Member)) {
        throw '-Member is required when -Mode Method is used.'
    }

    $wantDecl = ($Member -ieq 'Declaration' -or $Member -ieq 'classDeclaration')
    $wantScope = ''
    $wantName = $Member
    if ($Member.IndexOf('.') -gt 0) {
        $dotParts = $Member -split '\.', 2
        $wantScope = $dotParts[0]
        $wantName = $dotParts[1]
    }

    $reader = [System.Xml.XmlTextReader]::new($Resolved.FullPath)
    $reader.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit

    $found = $null
    $seenNames = [System.Collections.Generic.List[string]]::new()

    $inSourceCode = $false
    $inDeclaration = $false
    $declStartLine = 0
    $declBuf = [System.Text.StringBuilder]::new()

    $inMethod = $false
    $methodDepth = -1
    $methodStartLine = 0
    $inName = $false
    $inSource = $false
    $curMethodName = ''
    $curSourceBuf = [System.Text.StringBuilder]::new()

    # Track optional AxForm DataSource/Control scope inside <SourceCode>
    $inDataSource = $false
    $inControl = $false
    $curScopeName = ''
    $inScopeNameEl = $false

    try {
        while ($reader.Read()) {
            $nt = $reader.NodeType
            if ($nt -eq [System.Xml.XmlNodeType]::Element) {
                $local = $reader.LocalName
                if ($reader.Depth -eq 1 -and $local -eq 'SourceCode') {
                    $inSourceCode = (-not $reader.IsEmptyElement)
                    continue
                }
                if (-not $inSourceCode) { continue }

                if ($local -eq 'Declaration' -and -not $inMethod) {
                    if ($wantDecl) {
                        $inDeclaration = (-not $reader.IsEmptyElement)
                        $declStartLine = $reader.LineNumber
                        $null = $declBuf.Clear()
                    }
                    continue
                }
                if ($local -eq 'DataSource' -and -not $inMethod) {
                    $inDataSource = (-not $reader.IsEmptyElement)
                    $curScopeName = ''
                    continue
                }
                if ($local -eq 'Control' -and -not $inMethod) {
                    $inControl = (-not $reader.IsEmptyElement)
                    $curScopeName = ''
                    continue
                }
                if (($inDataSource -or $inControl) -and -not $inMethod -and $local -eq 'Name') {
                    $inScopeNameEl = (-not $reader.IsEmptyElement)
                    continue
                }
                if ($local -eq 'Method' -and -not $inMethod) {
                    $inMethod = (-not $reader.IsEmptyElement)
                    $methodDepth = $reader.Depth
                    $methodStartLine = $reader.LineNumber
                    $curMethodName = ''
                    $null = $curSourceBuf.Clear()
                    continue
                }
                if ($inMethod -and $reader.Depth -eq ($methodDepth + 1)) {
                    if ($local -eq 'Name') { $inName = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'Source') { $inSource = (-not $reader.IsEmptyElement) }
                }
            } elseif ($nt -eq [System.Xml.XmlNodeType]::Text -or $nt -eq [System.Xml.XmlNodeType]::CDATA -or $nt -eq [System.Xml.XmlNodeType]::SignificantWhitespace) {
                if ($inDeclaration) {
                    $null = $declBuf.Append($reader.Value)
                } elseif ($inScopeNameEl) {
                    $curScopeName += $reader.Value
                } elseif ($inName) {
                    $curMethodName += $reader.Value
                } elseif ($inSource) {
                    $null = $curSourceBuf.Append($reader.Value)
                }
            } elseif ($nt -eq [System.Xml.XmlNodeType]::EndElement) {
                $local = $reader.LocalName
                if ($reader.Depth -eq 1 -and $local -eq 'SourceCode') {
                    $inSourceCode = $false
                    break
                }
                if ($inDeclaration -and $local -eq 'Declaration') {
                    $inDeclaration = $false
                    $found = [pscustomobject]@{
                        Member    = 'Declaration'
                        StartLine = $declStartLine
                        EndLine   = $reader.LineNumber
                        Source    = $declBuf.ToString()
                    }
                    break
                }
                if ($inScopeNameEl -and $local -eq 'Name') {
                    $inScopeNameEl = $false
                    $curScopeName = $curScopeName.Trim()
                }
                if ($inMethod) {
                    if ($inName -and $local -eq 'Name') {
                        $inName = $false
                        $curMethodName = $curMethodName.Trim()
                    } elseif ($inSource -and $local -eq 'Source') {
                        $inSource = $false
                    } elseif ($local -eq 'Method' -and $reader.Depth -eq $methodDepth) {
                        $inMethod = $false
                        $endLine = $reader.LineNumber
                        $qualified = if (-not [string]::IsNullOrWhiteSpace($curScopeName)) { "$curScopeName.$curMethodName" } else { $curMethodName }
                        $seenNames.Add($qualified)

                        $isMatch = $false
                        if (-not [string]::IsNullOrWhiteSpace($wantScope)) {
                            $isMatch = ($curScopeName -ieq $wantScope -and $curMethodName -ieq $wantName)
                        } else {
                            $isMatch = ($curMethodName -ieq $wantName)
                            if (-not $isMatch -and $wantDecl -and $curMethodName -ieq 'classDeclaration') {
                                $isMatch = $true
                            }
                        }

                        if ($isMatch) {
                            $found = [pscustomobject]@{
                                Member    = $qualified
                                StartLine = $methodStartLine
                                EndLine   = $endLine
                                Source    = $curSourceBuf.ToString()
                            }
                            break
                        }
                    }
                } elseif ($local -eq 'DataSource') {
                    $inDataSource = $false
                    $curScopeName = ''
                } elseif ($local -eq 'Control') {
                    $inControl = $false
                    $curScopeName = ''
                }
            }
        }
    } finally {
        $reader.Close()
    }

    if ($null -eq $found) {
        $suggestions = @($seenNames | Where-Object { $_ -like "*$wantName*" } | Select-Object -First 5)
        $hint = if ($suggestions.Count -gt 0) { " Close matches: $($suggestions -join ', ')." } else { '' }
        throw "Method '$Member' not found in $($Resolved.AxType) '$($Resolved.ElementName)'.$hint"
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Member: $($found.Member)")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    $lines.Add("Lines: $($found.StartLine)-$($found.EndLine)")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    $lines.Add('---')

    $bodyText = $found.Source -replace '\r\n', "`n" -replace '\r', "`n"
    $bodyLines = @($bodyText -split "`n")
    # Trim leading and trailing blank lines only, preserving internal indentation
    $firstNonEmpty = 0
    while ($firstNonEmpty -lt $bodyLines.Count -and [string]::IsNullOrWhiteSpace($bodyLines[$firstNonEmpty])) {
        $firstNonEmpty++
    }
    $lastNonEmpty = $bodyLines.Count - 1
    while ($lastNonEmpty -ge $firstNonEmpty -and [string]::IsNullOrWhiteSpace($bodyLines[$lastNonEmpty])) {
        $lastNonEmpty--
    }
    for ($i = $firstNonEmpty; $i -le $lastNonEmpty; $i++) {
        $lines.Add($bodyLines[$i])
    }

    return @($lines)
}

Export-ModuleMember -Function @(
    'Format-XppTypeDisplay'
    'Test-MethodWrappable'
    'Read-MethodsFromXppMetadata'
    'Read-MethodsFromSourceXml'
    'Get-XppMethods'
    'Get-XppMethodBody'
)
