<#
.SYNOPSIS
  Outline and Schema extractors for X++ metadata elements (tables, table extensions,
  data entities, views, enums, EDTs, classes, forms, and streaming AxReport outlines
  that skip RDL <Text> blobs).
#>

$ErrorActionPreference = 'Stop'

if (-not (Get-Command -Name 'Read-XmlDocumentSafe' -ErrorAction SilentlyContinue)) {
    Import-Module -Name (Join-Path $PSScriptRoot 'Common.psm1') -DisableNameChecking
}
if (-not (Get-Command -Name 'Find-XppMetadataExtensionFiles' -ErrorAction SilentlyContinue)) {
    Import-Module -Name (Join-Path $PSScriptRoot 'Discovery.psm1') -DisableNameChecking
}
if (-not (Get-Command -Name 'Count-FormControlsRecursive' -ErrorAction SilentlyContinue)) {
    Import-Module -Name (Join-Path $PSScriptRoot 'FormControlsView.psm1') -DisableNameChecking
}

function Get-XppReportOutline {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$RefMetadata,
        [string]$CustomMetadata
    )

    $fi = [System.IO.FileInfo]::new($Resolved.FullPath)
    $sizeKb = [math]::Round($fi.Length / 1KB, 1)
    $lineCount = Get-FileLineCountFast -Path $Resolved.FullPath

    $props = [ordered]@{}
    $dataSets = [System.Collections.Generic.List[object]]::new()
    $designs = [System.Collections.Generic.List[object]]::new()
    $dataMethodCount = 0
    $paramCount = 0

    $settings = [System.Xml.XmlReaderSettings]::new()
    $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
    $settings.IgnoreComments = $true

    $reader = [System.Xml.XmlReader]::Create($Resolved.FullPath, $settings)
    $inDataSets = $false
    $inDesigns = $false
    $inDataMethods = $false
    $inParams = $false
    $curDs = $null
    $curDesign = $null
    $scalarPropNames = @('Name', 'Label', 'HelpText', 'ConfigurationKey', 'StyleTemplate')

    try {
        $hasNode = $reader.Read()
        while ($hasNode) {
            if ($reader.NodeType -eq [System.Xml.XmlNodeType]::Element) {
                $local = $reader.LocalName
                $depth = $reader.Depth

                # Never read giant SSRS RDL <Text> blobs into memory
                if ($local -eq 'Text') {
                    $reader.Skip()
                    $hasNode = (-not $reader.EOF)
                    continue
                }

                if ($depth -eq 1) {
                    if ($local -eq 'DataSets') { $inDataSets = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'Designs') { $inDesigns = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'DataMethods') { $inDataMethods = (-not $reader.IsEmptyElement) }
                    elseif ($local -eq 'DefaultParameterGroup') { $inParams = (-not $reader.IsEmptyElement) }
                    elseif ($scalarPropNames -contains $local) {
                        $val = $reader.ReadElementContentAsString().Trim()
                        if (-not [string]::IsNullOrWhiteSpace($val)) { $props[$local] = $val }
                        $hasNode = (-not $reader.EOF)
                        continue
                    }
                } elseif ($inDataSets) {
                    if ($depth -eq 2 -and $local -eq 'AxReportDataSet') {
                        $curDs = [ordered]@{ Name = ''; DataSourceType = ''; Query = '' }
                        if ($reader.IsEmptyElement) {
                            $dataSets.Add([pscustomobject]$curDs)
                            $curDs = $null
                        }
                    } elseif ($depth -eq 3 -and $null -ne $curDs -and ($local -in @('Name', 'DataSourceType', 'Query'))) {
                        $curDs[$local] = $reader.ReadElementContentAsString().Trim()
                        $hasNode = (-not $reader.EOF)
                        continue
                    }
                } elseif ($inDesigns) {
                    if ($depth -eq 2 -and $local -eq 'AxReportDesign') {
                        $curDesign = [ordered]@{ Name = ''; Caption = ''; StyleTemplate = '' }
                        if ($reader.IsEmptyElement) {
                            $designs.Add([pscustomobject]$curDesign)
                            $curDesign = $null
                        }
                    } elseif ($depth -eq 3 -and $null -ne $curDesign -and ($local -in @('Name', 'Caption', 'StyleTemplate'))) {
                        $curDesign[$local] = $reader.ReadElementContentAsString().Trim()
                        $hasNode = (-not $reader.EOF)
                        continue
                    }
                } elseif ($inDataMethods -and $depth -eq 2) {
                    $dataMethodCount++
                } elseif ($inParams -and $local -eq 'AxReportParameterBase') {
                    $paramCount++
                }
            } elseif ($reader.NodeType -eq [System.Xml.XmlNodeType]::EndElement) {
                $local = $reader.LocalName
                $depth = $reader.Depth
                if ($depth -eq 1) {
                    if ($local -eq 'DataSets') { $inDataSets = $false }
                    elseif ($local -eq 'Designs') { $inDesigns = $false }
                    elseif ($local -eq 'DataMethods') { $inDataMethods = $false }
                    elseif ($local -eq 'DefaultParameterGroup') { $inParams = $false }
                } elseif ($depth -eq 2) {
                    if ($local -eq 'AxReportDataSet' -and $null -ne $curDs) {
                        $dataSets.Add([pscustomobject]$curDs)
                        $curDs = $null
                    } elseif ($local -eq 'AxReportDesign' -and $null -ne $curDesign) {
                        $designs.Add([pscustomobject]$curDesign)
                        $curDesign = $null
                    }
                }
            }
            $hasNode = $reader.Read()
        }
    } finally {
        $reader.Close()
    }

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType))")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    $xppStatus = if ($Resolved.HasXppMetadata) { 'Available' } else { 'Unavailable' }
    $lines.Add("Size: $sizeKb KB | Lines: $lineCount | XppMetadata: $xppStatus")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }

    $propParts = [System.Collections.Generic.List[string]]::new()
    foreach ($k in $props.Keys) {
        $propParts.Add("$k=$($props[$k])")
    }
    if ($propParts.Count -gt 0) {
        $lines.Add("Properties: $($propParts -join ' | ')")
    }
    $lines.Add("Counts: DataSets=$($dataSets.Count), Designs=$($designs.Count), DataMethods=$dataMethodCount, Parameters=$paramCount")

    if ($dataSets.Count -gt 0) {
        $lines.Add("DataSets ($($dataSets.Count)):")
        foreach ($ds in $dataSets) {
            $dsType = if (-not [string]::IsNullOrWhiteSpace($ds.DataSourceType)) { " [$($ds.DataSourceType)]" } else { '' }
            $dpInfo = ''
            if ($ds.Query -match '(?i)FROM\s+([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)') {
                $dpInfo = " (DP=$($Matches[1]), Table=$($Matches[2]))"
            }
            $queryText = if (-not [string]::IsNullOrWhiteSpace($ds.Query)) { " | $($ds.Query)" } else { '' }
            $lines.Add("  $($ds.Name)$dsType$dpInfo$queryText")
        }
    }

    if ($designs.Count -gt 0) {
        $lines.Add("Designs ($($designs.Count)):")
        foreach ($d in $designs) {
            $extra = [System.Collections.Generic.List[string]]::new()
            if (-not [string]::IsNullOrWhiteSpace($d.Caption)) { $extra.Add("Caption=$($d.Caption)") }
            if (-not [string]::IsNullOrWhiteSpace($d.StyleTemplate)) { $extra.Add("Style=$($d.StyleTemplate)") }
            $suffix = if ($extra.Count -gt 0) { " ($($extra -join ', '))" } else { '' }
            $lines.Add("  $($d.Name)$suffix")
        }
    }

    $extFiles = @(Find-XppMetadataExtensionFiles -ElementName $Resolved.ElementName -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    $lines.Add("Extensions: $($extFiles.Count) metadata extension file(s) found (run -Mode Extensions for CoC classes too)")
    foreach ($ef in ($extFiles | Select-Object -First 5)) {
        $lines.Add("  $ef")
    }

    return @($lines)
}

function Get-XppOutline {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$RefMetadata,
        [string]$CustomMetadata
    )

    if ($Resolved.AxType -eq 'AxReport') {
        return (Get-XppReportOutline -Resolved $Resolved -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    }

    $fi = [System.IO.FileInfo]::new($Resolved.FullPath)
    $sizeKb = [math]::Round($fi.Length / 1KB, 1)
    $lineCount = Get-FileLineCountFast -Path $Resolved.FullPath
    $doc = Read-XmlDocumentSafe -Path $Resolved.FullPath
    $root = $doc.DocumentElement

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType))")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    $xppStatus = if ($Resolved.HasXppMetadata) { 'Available' } else { 'Unavailable' }
    $lines.Add("Size: $sizeKb KB | Lines: $lineCount | XppMetadata: $xppStatus")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }

    $scalarKeys = @(
        'Name', 'Extends', 'Label', 'HelpText', 'TitleField1', 'TitleField2',
        'TableGroup', 'TableType', 'PrimaryIndex', 'ClusteredIndex', 'ReplacementKey',
        'CacheLookup', 'ConfigurationKey', 'CountryRegionCodes', 'FormRef',
        'EnumType', 'StringSize', 'ReferenceTable', 'UseEnumValue', 'IsExtensible',
        'IsPublic', 'PublicEntityName', 'PublicCollectionName',
        'DataManagementEnabled', 'DataManagementStagingTable', 'PrimaryKey', 'Style'
    )

    $propList = [System.Collections.Generic.List[string]]::new()
    $xsiType = Get-XmlXsiType -Element $root
    if (-not [string]::IsNullOrWhiteSpace($xsiType)) {
        $propList.Add("XsiType=$xsiType")
    }
    foreach ($key in $scalarKeys) {
        $val = Get-XmlChildText -Parent $root -LocalName $key
        if (-not [string]::IsNullOrWhiteSpace($val)) {
            $propList.Add("$key=$val")
        }
    }

    # For AxForm, surface key Design properties (Caption, Pattern, Style, DataSource)
    $designEl = Get-XmlChildElement -Parent $root -LocalName 'Design'
    if ($null -ne $designEl) {
        foreach ($dKey in @('Caption', 'Pattern', 'PatternVersion', 'Style', 'DataSource', 'TitleDataSource')) {
            $dVal = Get-XmlChildText -Parent $designEl -LocalName $dKey
            if (-not [string]::IsNullOrWhiteSpace($dVal)) {
                $propList.Add("Design.$dKey=$dVal")
            }
        }
    }

    # For AxClass, pull Extends / Implements / IsAbstract / IsFinal from XppMetadata when available
    if ($Resolved.AxType -eq 'AxClass' -and $Resolved.HasXppMetadata) {
        $metaDoc = Read-XmlDocumentSafe -Path $Resolved.XppMetadataPath
        $metaRoot = $metaDoc.DocumentElement
        foreach ($mKey in @('Extends', 'IsAbstract', 'IsFinal', 'IsStatic', 'IsPublic')) {
            $mVal = Get-XmlChildText -Parent $metaRoot -LocalName $mKey
            if (-not [string]::IsNullOrWhiteSpace($mVal)) {
                $propList.Add("$mKey=$mVal")
            }
        }
        $implEl = Get-XmlChildElement -Parent $metaRoot -LocalName 'Implements'
        if ($null -ne $implEl) {
            $impls = @(Get-XmlChildElements -Parent $implEl | ForEach-Object { $_.InnerText.Trim() } | Where-Object { $_ })
            if ($impls.Count -gt 0) {
                $propList.Add("Implements=$($impls -join ',')")
            }
        }
    }

    if ($propList.Count -gt 0) {
        $lines.Add('Properties:')
        # Group 4 properties per line for readability and low line count
        for ($i = 0; $i -lt $propList.Count; $i += 4) {
            $end = [math]::Min($i + 3, $propList.Count - 1)
            $chunk = for ($j = $i; $j -le $end; $j++) { $propList[$j] }
            $lines.Add("  $($chunk -join ' | ')")
        }
    }

    # Section counts
    $counts = [System.Collections.Generic.List[string]]::new()
    $sectionNames = @('Fields', 'FieldGroups', 'Indexes', 'Relations', 'DeleteActions', 'Mappings', 'EnumValues', 'DataSources', 'Keys', 'Ranges', 'Parts')
    foreach ($sec in $sectionNames) {
        $secEl = Get-XmlChildElement -Parent $root -LocalName $sec
        if ($null -ne $secEl) {
            $n = @(Get-XmlChildElements -Parent $secEl).Count
            $counts.Add("$sec=$n")
        }
    }

    $sourceCodeEl = Get-XmlChildElement -Parent $root -LocalName 'SourceCode'
    if ($null -ne $sourceCodeEl) {
        $methodsEl = Get-XmlChildElement -Parent $sourceCodeEl -LocalName 'Methods'
        $mCount = if ($null -ne $methodsEl) { @(Get-XmlChildElements -Parent $methodsEl -LocalName 'Method').Count } else { 0 }
        $counts.Add("Methods=$mCount")
    }

    if ($null -ne $designEl) {
        $ctrlEl = Get-XmlChildElement -Parent $designEl -LocalName 'Controls'
        if ($null -ne $ctrlEl) {
            $counts.Add("Controls=$(Count-FormControlsRecursive -ControlsContainer $ctrlEl)")
        }
    } else {
        $extCtrlEl = Get-XmlChildElement -Parent $root -LocalName 'Controls'
        if ($null -ne $extCtrlEl) {
            $counts.Add("Controls=$(Count-FormControlsRecursive -ControlsContainer $extCtrlEl)")
        }
    }

    if ($counts.Count -gt 0) {
        $lines.Add("Counts: $($counts -join ', ')")
    }

    $extFiles = @(Find-XppMetadataExtensionFiles -ElementName $Resolved.ElementName -RefMetadata $RefMetadata -CustomMetadata $CustomMetadata)
    $lines.Add("Extensions: $($extFiles.Count) metadata extension file(s) found (run -Mode Extensions for CoC classes too)")
    foreach ($ef in ($extFiles | Select-Object -First 5)) {
        $lines.Add("  $ef")
    }

    return @($lines)
}

function Format-TableFieldLine {
    param(
        [Parameter(Mandatory)][System.Xml.XmlElement]$FieldEl,
        [Parameter(Mandatory)][string]$AxType
    )

    $name = Get-XmlChildText -Parent $FieldEl -LocalName 'Name'
    $rawType = Get-XmlXsiType -Element $FieldEl
    $shortType = $rawType -replace '^AxTableField', '' -replace '^AxDataEntityView', ''
    if ([string]::IsNullOrWhiteSpace($shortType)) { $shortType = 'Field' }

    $mandatory = Get-XmlChildText -Parent $FieldEl -LocalName 'Mandatory'
    $mandText = if ($mandatory -eq 'Yes') { 'Mandatory' } else { 'Optional' }

    $label = Get-XmlChildText -Parent $FieldEl -LocalName 'Label'
    if ([string]::IsNullOrWhiteSpace($label)) { $label = '-' }

    if ($AxType -eq 'AxDataEntityView') {
        $ds = Get-XmlChildText -Parent $FieldEl -LocalName 'DataSource'
        $df = Get-XmlChildText -Parent $FieldEl -LocalName 'DataField'
        $edt = Get-XmlChildText -Parent $FieldEl -LocalName 'ExtendedDataType'
        $binding = if (-not [string]::IsNullOrWhiteSpace($ds) -and -not [string]::IsNullOrWhiteSpace($df)) {
            "$ds.$df"
        } elseif (-not [string]::IsNullOrWhiteSpace($edt)) {
            $edt
        } else {
            '-'
        }
        return "  $name | $shortType | $binding | $mandText | $label"
    }

    $edt = Get-XmlChildText -Parent $FieldEl -LocalName 'ExtendedDataType'
    $enumType = Get-XmlChildText -Parent $FieldEl -LocalName 'EnumType'
    $typeRef = if (-not [string]::IsNullOrWhiteSpace($edt)) {
        $edt
    } elseif (-not [string]::IsNullOrWhiteSpace($enumType)) {
        "Enum:$enumType"
    } else {
        '-'
    }

    return "  $name | $shortType | $typeRef | $mandText | $label"
}

function Format-RelationConstraints {
    param([System.Xml.XmlElement]$ConstraintsEl)

    if ($null -eq $ConstraintsEl) { return '' }
    $parts = [System.Collections.Generic.List[string]]::new()
    foreach ($c in (Get-XmlChildElements -Parent $ConstraintsEl)) {
        $cType = Get-XmlXsiType -Element $c
        $field = Get-XmlChildText -Parent $c -LocalName 'Field'
        $relField = Get-XmlChildText -Parent $c -LocalName 'RelatedField'
        $valStr = Get-XmlChildText -Parent $c -LocalName 'ValueStr'
        if ([string]::IsNullOrWhiteSpace($valStr)) {
            $valStr = Get-XmlChildText -Parent $c -LocalName 'Value'
        }
        if ($cType -like '*RelatedFixed*') {
            $parts.Add("Related.$relField==$valStr")
        } elseif ($cType -like '*Fixed*') {
            $parts.Add("$field==$valStr")
        } else {
            $parts.Add("$field==$relField")
        }
    }
    return ($parts -join '; ')
}

function Get-XppSchema {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [string]$Filter
    )

    $doc = Read-XmlDocumentSafe -Path $Resolved.FullPath
    $root = $doc.DocumentElement
    $hasFilter = -not [string]::IsNullOrWhiteSpace($Filter)

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Mode: Schema")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    if ($hasFilter) {
        $lines.Add("Filter: $Filter")
    }

    if ($Resolved.AxType -in @('AxEnum', 'AxEnumExtension')) {
        $props = [System.Collections.Generic.List[string]]::new()
        foreach ($k in @('Label', 'HelpText', 'UseEnumValue', 'IsExtensible', 'ConfigurationKey')) {
            $v = Get-XmlChildText -Parent $root -LocalName $k
            if (-not [string]::IsNullOrWhiteSpace($v)) { $props.Add("$k=$v") }
        }
        if ($props.Count -gt 0) {
            $lines.Add("Properties: $($props -join ' | ')")
        }

        $valsEl = Get-XmlChildElement -Parent $root -LocalName 'EnumValues'
        $allVals = if ($null -ne $valsEl) { @(Get-XmlChildElements -Parent $valsEl -LocalName 'AxEnumValue') } else { @() }
        $matched = [System.Collections.Generic.List[string]]::new()
        $idx = 0
        foreach ($v in $allVals) {
            $vName = Get-XmlChildText -Parent $v -LocalName 'Name'
            $vNum = Get-XmlChildText -Parent $v -LocalName 'Value'
            if ([string]::IsNullOrWhiteSpace($vNum)) { $vNum = "$idx" }
            $vLabel = Get-XmlChildText -Parent $v -LocalName 'Label'
            if ([string]::IsNullOrWhiteSpace($vLabel)) { $vLabel = '-' }
            $line = "  $vNum | $vName | $vLabel"
            if (-not $hasFilter -or $line -like $Filter) {
                $matched.Add($line)
            }
            $idx++
        }
        $lines.Add("EnumValues ($($matched.Count)/$($allVals.Count)):")
        foreach ($m in $matched) { $lines.Add($m) }
        return @($lines)
    }

    if ($Resolved.AxType -in @('AxEdt', 'AxEdtExtension')) {
        $edtType = (Get-XmlXsiType -Element $root) -replace '^AxEdt', ''
        if (-not [string]::IsNullOrWhiteSpace($edtType)) {
            $lines.Add("Type: $edtType")
        }
        $edtProps = @(
            'Extends', 'StringSize', 'EnumType', 'ReferenceTable', 'Label', 'HelpText',
            'ConfigurationKey', 'CountryRegionCodes', 'AllowNegative', 'NoOfDecimals', 'DisplayLength'
        )
        foreach ($k in $edtProps) {
            $v = Get-XmlChildText -Parent $root -LocalName $k
            if (-not [string]::IsNullOrWhiteSpace($v)) {
                $entry = "  $k = $v"
                if (-not $hasFilter -or $entry -like $Filter) {
                    $lines.Add($entry)
                }
            }
        }
        $relEl = Get-XmlChildElement -Parent $root -LocalName 'Relations'
        if ($null -ne $relEl) {
            $rels = @(Get-XmlChildElements -Parent $relEl)
            if ($rels.Count -gt 0) {
                $lines.Add("Relations ($($rels.Count)):")
                foreach ($r in $rels) {
                    $t = Get-XmlChildText -Parent $r -LocalName 'Table'
                    $rf = Get-XmlChildText -Parent $r -LocalName 'RelatedField'
                    $entry = "  -> $t.$rf"
                    if (-not $hasFilter -or $entry -like $Filter) { $lines.Add($entry) }
                }
            }
        }
        return @($lines)
    }

    if ($Resolved.AxType -notin @('AxTable', 'AxDataEntityView', 'AxTableExtension', 'AxView')) {
        $lines.Add("Schema mode supports AxTable, AxDataEntityView, AxTableExtension, AxView, AxEnum, and AxEdt (got '$($Resolved.AxType)'). Use -Mode Outline or -Mode Controls instead.")
        return @($lines)
    }

    # Fields
    $fieldsEl = Get-XmlChildElement -Parent $root -LocalName 'Fields'
    $allFields = if ($null -ne $fieldsEl) { @(Get-XmlChildElements -Parent $fieldsEl) } else { @() }
    $matchedFields = [System.Collections.Generic.List[string]]::new()
    foreach ($f in $allFields) {
        $line = Format-TableFieldLine -FieldEl $f -AxType $Resolved.AxType
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedFields.Add($line)
        }
    }
    $lines.Add("Fields ($($matchedFields.Count)/$($allFields.Count)):")
    foreach ($l in $matchedFields) { $lines.Add($l) }

    # FieldGroups
    $fgEl = Get-XmlChildElement -Parent $root -LocalName 'FieldGroups'
    $allFgs = if ($null -ne $fgEl) { @(Get-XmlChildElements -Parent $fgEl) } else { @() }
    $matchedFgs = [System.Collections.Generic.List[string]]::new()
    foreach ($fg in $allFgs) {
        $fgName = Get-XmlChildText -Parent $fg -LocalName 'Name'
        $fgLabel = Get-XmlChildText -Parent $fg -LocalName 'Label'
        if ([string]::IsNullOrWhiteSpace($fgLabel)) { $fgLabel = '-' }
        $fgFieldsEl = Get-XmlChildElement -Parent $fg -LocalName 'Fields'
        $fgFieldNames = if ($null -ne $fgFieldsEl) {
            @(Get-XmlChildElements -Parent $fgFieldsEl | ForEach-Object { Get-XmlChildText -Parent $_ -LocalName 'DataField' } | Where-Object { $_ })
        } else { @() }
        $line = "  $fgName | $fgLabel | Fields($($fgFieldNames -join ', '))"
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedFgs.Add($line)
        }
    }
    if ($allFgs.Count -gt 0 -or -not $hasFilter) {
        $lines.Add("FieldGroups ($($matchedFgs.Count)/$($allFgs.Count)):")
        foreach ($l in $matchedFgs) { $lines.Add($l) }
    }

    # FieldGroupExtensions (AxTableExtension)
    $fgeEl = Get-XmlChildElement -Parent $root -LocalName 'FieldGroupExtensions'
    if ($null -ne $fgeEl) {
        $allFges = @(Get-XmlChildElements -Parent $fgeEl)
        if ($allFges.Count -gt 0) {
            $matchedFges = [System.Collections.Generic.List[string]]::new()
            foreach ($fge in $allFges) {
                $fgeName = Get-XmlChildText -Parent $fge -LocalName 'Name'
                $fgeFieldsEl = Get-XmlChildElement -Parent $fge -LocalName 'Fields'
                $fgeFieldNames = if ($null -ne $fgeFieldsEl) {
                    @(Get-XmlChildElements -Parent $fgeFieldsEl | ForEach-Object { Get-XmlChildText -Parent $_ -LocalName 'DataField' } | Where-Object { $_ })
                } else { @() }
                $line = "  $fgeName | +Fields($($fgeFieldNames -join ', '))"
                if (-not $hasFilter -or $line -like $Filter) { $matchedFges.Add($line) }
            }
            $lines.Add("FieldGroupExtensions ($($matchedFges.Count)/$($allFges.Count)):")
            foreach ($l in $matchedFges) { $lines.Add($l) }
        }
    }

    # Indexes (or Keys for AxDataEntityView)
    $idxContainerName = if ($Resolved.AxType -eq 'AxDataEntityView') { 'Keys' } else { 'Indexes' }
    $idxEl = Get-XmlChildElement -Parent $root -LocalName $idxContainerName
    $allIdxs = if ($null -ne $idxEl) { @(Get-XmlChildElements -Parent $idxEl) } else { @() }
    $matchedIdxs = [System.Collections.Generic.List[string]]::new()
    foreach ($idx in $allIdxs) {
        $iName = Get-XmlChildText -Parent $idx -LocalName 'Name'
        $allowDup = Get-XmlChildText -Parent $idx -LocalName 'AllowDuplicates'
        $altKey = Get-XmlChildText -Parent $idx -LocalName 'AlternateKey'
        $dupText = if (-not [string]::IsNullOrWhiteSpace($allowDup)) {
            $allowDup
        } elseif ($altKey -eq 'Yes') {
            'No (AlternateKey)'
        } else {
            'Yes'
        }
        $iFieldsEl = Get-XmlChildElement -Parent $idx -LocalName 'Fields'
        $iFieldNames = if ($null -ne $iFieldsEl) {
            @(Get-XmlChildElements -Parent $iFieldsEl | ForEach-Object { Get-XmlChildText -Parent $_ -LocalName 'DataField' } | Where-Object { $_ })
        } else { @() }
        $line = "  $iName | AllowDuplicates=$dupText | Fields($($iFieldNames -join ', '))"
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedIdxs.Add($line)
        }
    }
    if ($allIdxs.Count -gt 0 -or -not $hasFilter) {
        $lines.Add("$idxContainerName ($($matchedIdxs.Count)/$($allIdxs.Count)):")
        foreach ($l in $matchedIdxs) { $lines.Add($l) }
    }

    # Relations
    $relEl = Get-XmlChildElement -Parent $root -LocalName 'Relations'
    $allRels = if ($null -ne $relEl) { @(Get-XmlChildElements -Parent $relEl) } else { @() }
    $matchedRels = [System.Collections.Generic.List[string]]::new()
    foreach ($rel in $allRels) {
        $rName = Get-XmlChildText -Parent $rel -LocalName 'Name'
        $rTable = Get-XmlChildText -Parent $rel -LocalName 'RelatedTable'
        $cEl = Get-XmlChildElement -Parent $rel -LocalName 'Constraints'
        $cText = Format-RelationConstraints -ConstraintsEl $cEl
        $line = "  $rName | -> $rTable | $cText"
        if (-not $hasFilter -or $line -like $Filter) {
            $matchedRels.Add($line)
        }
    }
    if ($allRels.Count -gt 0 -or -not $hasFilter) {
        $lines.Add("Relations ($($matchedRels.Count)/$($allRels.Count)):")
        foreach ($l in $matchedRels) { $lines.Add($l) }
    }

    return @($lines)
}

Export-ModuleMember -Function @(
    'Get-XppReportOutline'
    'Get-XppOutline'
    'Format-TableFieldLine'
    'Format-RelationConstraints'
    'Get-XppSchema'
)
