<#
.SYNOPSIS
  Controls mode extractor: recursive AxForm / AxFormExtension control hierarchy,
  ancestor-chain filtering, and -MaxDepth truncation.
#>

$ErrorActionPreference = 'Stop'

if (-not (Get-Command -Name 'Read-XmlDocumentSafe' -ErrorAction SilentlyContinue)) {
    Import-Module -Name (Join-Path $PSScriptRoot 'Common.psm1') -DisableNameChecking
}

function Count-FormControlsRecursive {
    param([System.Xml.XmlNode]$ControlsContainer)

    if ($null -eq $ControlsContainer) { return 0 }
    $total = 0
    foreach ($child in $ControlsContainer.ChildNodes) {
        if ($child.NodeType -ne [System.Xml.XmlNodeType]::Element) { continue }
        if ($child.LocalName -eq 'AxFormControl') {
            $total++
            $nested = Get-XmlChildElement -Parent $child -LocalName 'Controls'
            if ($null -ne $nested) {
                $total += Count-FormControlsRecursive -ControlsContainer $nested
            }
        } elseif ($child.LocalName -eq 'AxFormExtensionControl') {
            $total++
            $fc = Get-XmlChildElement -Parent $child -LocalName 'FormControl'
            if ($null -ne $fc) {
                $nested = Get-XmlChildElement -Parent $fc -LocalName 'Controls'
                if ($null -ne $nested) {
                    $total += Count-FormControlsRecursive -ControlsContainer $nested
                }
            }
        }
    }
    return $total
}

function Build-FormControlNode {
    param(
        [Parameter(Mandatory)][System.Xml.XmlElement]$ControlEl,
        [int]$Depth,
        [int]$MaxDepth,
        [string]$Filter
    )

    $name = Get-XmlChildText -Parent $ControlEl -LocalName 'Name'
    $ctrlType = Get-XmlChildText -Parent $ControlEl -LocalName 'Type'
    if ([string]::IsNullOrWhiteSpace($ctrlType)) {
        $ctrlType = ((Get-XmlXsiType -Element $ControlEl) -replace '^AxForm', '' -replace 'Control$', '')
    }
    if ([string]::IsNullOrWhiteSpace($ctrlType)) { $ctrlType = 'Control' }

    $ds = Get-XmlChildText -Parent $ControlEl -LocalName 'DataSource'
    $df = Get-XmlChildText -Parent $ControlEl -LocalName 'DataField'
    $dg = Get-XmlChildText -Parent $ControlEl -LocalName 'DataGroup'
    $dm = Get-XmlChildText -Parent $ControlEl -LocalName 'DataMethod'
    $mi = Get-XmlChildText -Parent $ControlEl -LocalName 'MenuItemName'
    $caption = Get-XmlChildText -Parent $ControlEl -LocalName 'Caption'
    $text = Get-XmlChildText -Parent $ControlEl -LocalName 'Text'

    $bindings = [System.Collections.Generic.List[string]]::new()
    if (-not [string]::IsNullOrWhiteSpace($ds) -and -not [string]::IsNullOrWhiteSpace($df)) {
        $bindings.Add("$ds.$df")
    } elseif (-not [string]::IsNullOrWhiteSpace($df)) {
        $bindings.Add("Field=$df")
    }
    if (-not [string]::IsNullOrWhiteSpace($ds) -and -not [string]::IsNullOrWhiteSpace($dg)) {
        $bindings.Add("$ds.DataGroup=$dg")
    } elseif (-not [string]::IsNullOrWhiteSpace($dg)) {
        $bindings.Add("DataGroup=$dg")
    }
    if (-not [string]::IsNullOrWhiteSpace($dm)) { $bindings.Add("Method=$dm") }
    if (-not [string]::IsNullOrWhiteSpace($mi)) { $bindings.Add("MenuItem=$mi") }

    $bindStr = if ($bindings.Count -gt 0) { " ($($bindings -join ', '))" } else { '' }
    $label = "$name [$ctrlType]$bindStr"

    $hasFilter = -not [string]::IsNullOrWhiteSpace($Filter)
    $selfMatch = $false
    if ($hasFilter) {
        $searchable = "$name $df $dg $ds $dm $mi $caption $text"
        $selfMatch = ($name -like $Filter) -or ($df -like $Filter) -or ($dg -like $Filter) -or ($searchable -like $Filter)
    }

    $childNodes = [System.Collections.Generic.List[object]]::new()
    $hiddenChildCount = 0
    $controlsEl = Get-XmlChildElement -Parent $ControlEl -LocalName 'Controls'
    if ($null -ne $controlsEl) {
        $rawChildren = @(Get-XmlChildElements -Parent $controlsEl -LocalName 'AxFormControl')
        if (($Depth + 1) -lt $MaxDepth) {
            foreach ($ch in $rawChildren) {
                $built = Build-FormControlNode -ControlEl $ch -Depth ($Depth + 1) -MaxDepth $MaxDepth -Filter $Filter
                if ($null -ne $built) {
                    $childNodes.Add($built)
                }
            }
        } else {
            $hiddenChildCount = $rawChildren.Count
        }
    }

    if ($hasFilter -and -not $selfMatch -and $childNodes.Count -eq 0) {
        return $null
    }

    return [pscustomobject]@{
        Depth            = $Depth
        Label            = $label
        SelfMatch        = $selfMatch
        HiddenChildCount = $hiddenChildCount
        Children         = @($childNodes)
    }
}

function Emit-FormControlTree {
    param(
        [Parameter(Mandatory)][psobject]$Node,
        [Parameter(Mandatory)][System.Collections.Generic.List[string]]$Output,
        [bool]$MarkMatches
    )

    $indent = '  ' * $Node.Depth
    $hiddenSuffix = if ($Node.HiddenChildCount -gt 0) { " [+$($Node.HiddenChildCount) nested]" } else { '' }
    $matchSuffix = if ($MarkMatches -and $Node.SelfMatch) { '  <-- match' } else { '' }
    $Output.Add("$indent$($Node.Label)$hiddenSuffix$matchSuffix")
    foreach ($ch in $Node.Children) {
        Emit-FormControlTree -Node $ch -Output $Output -MarkMatches $MarkMatches
    }
}

function Get-XppFormControls {
    param(
        [Parameter(Mandatory)][psobject]$Resolved,
        [int]$MaxDepth = 5,
        [string]$Filter
    )

    if ($Resolved.AxType -notin @('AxForm', 'AxFormExtension')) {
        throw "-Mode Controls requires an AxForm or AxFormExtension element (got '$($Resolved.AxType)'). Pass -Type AxForm if a form shares the same name."
    }
    if ($MaxDepth -lt 1) {
        throw '-MaxDepth must be >= 1.'
    }

    $doc = Read-XmlDocumentSafe -Path $Resolved.FullPath
    $root = $doc.DocumentElement
    $hasFilter = -not [string]::IsNullOrWhiteSpace($Filter)

    $lines = [System.Collections.Generic.List[string]]::new()
    $lines.Add("Element: $($Resolved.ElementName) ($($Resolved.AxType)) | Mode: Controls (MaxDepth=$MaxDepth)")
    $lines.Add("Path: $($Resolved.RelativePath) [$($Resolved.RootKind)]")
    if ($Resolved.OtherMatches.Count -gt 0) {
        $lines.Add("Note: Other matching types: $($Resolved.OtherMatches -join ', ') (pass -Type <AxType> to select)")
    }
    if ($hasFilter) {
        $lines.Add("Filter: $Filter (showing matches with full ancestor chain)")
    }

    # DataSources
    $dsEl = Get-XmlChildElement -Parent $root -LocalName 'DataSources'
    $allDs = if ($null -ne $dsEl) { @(Get-XmlChildElements -Parent $dsEl) } else { @() }
    $lines.Add("DataSources ($($allDs.Count)):")
    foreach ($ds in $allDs) {
        $dsName = Get-XmlChildText -Parent $ds -LocalName 'Name'
        $dsTable = Get-XmlChildText -Parent $ds -LocalName 'Table'
        $joinSrc = Get-XmlChildText -Parent $ds -LocalName 'JoinSource'
        $linkType = Get-XmlChildText -Parent $ds -LocalName 'LinkType'
        $joinInfo = [System.Collections.Generic.List[string]]::new()
        if (-not [string]::IsNullOrWhiteSpace($joinSrc)) { $joinInfo.Add("JoinSource=$joinSrc") }
        if (-not [string]::IsNullOrWhiteSpace($linkType)) { $joinInfo.Add("LinkType=$linkType") }
        $joinSuffix = if ($joinInfo.Count -gt 0) { " ($($joinInfo -join ', '))" } else { '' }
        $lines.Add("  $dsName -> $dsTable$joinSuffix")
    }

    $lines.Add('Controls:')
    if ($Resolved.AxType -eq 'AxForm') {
        $designEl = Get-XmlChildElement -Parent $root -LocalName 'Design'
        $controlsEl = if ($null -ne $designEl) { Get-XmlChildElement -Parent $designEl -LocalName 'Controls' } else { $null }
        $topControls = if ($null -ne $controlsEl) { @(Get-XmlChildElements -Parent $controlsEl -LocalName 'AxFormControl') } else { @() }

        $emittedAny = $false
        foreach ($tc in $topControls) {
            $tree = Build-FormControlNode -ControlEl $tc -Depth 0 -MaxDepth $MaxDepth -Filter $Filter
            if ($null -ne $tree) {
                $emittedAny = $true
                Emit-FormControlTree -Node $tree -Output $lines -MarkMatches $hasFilter
            }
        }
        if (-not $emittedAny) {
            $lines.Add('  (no matching controls)')
        }
    } else {
        # AxFormExtension
        $controlsEl = Get-XmlChildElement -Parent $root -LocalName 'Controls'
        $extControls = if ($null -ne $controlsEl) { @(Get-XmlChildElements -Parent $controlsEl -LocalName 'AxFormExtensionControl') } else { @() }
        $emittedAny = $false
        foreach ($ec in $extControls) {
            $parentName = Get-XmlChildText -Parent $ec -LocalName 'Parent'
            $prevSib = Get-XmlChildText -Parent $ec -LocalName 'PreviousSibling'
            $fc = Get-XmlChildElement -Parent $ec -LocalName 'FormControl'
            if ($null -eq $fc) { continue }
            $tree = Build-FormControlNode -ControlEl $fc -Depth 1 -MaxDepth ($MaxDepth + 1) -Filter $Filter
            if ($null -ne $tree -or ($hasFilter -and $parentName -like $Filter)) {
                $emittedAny = $true
                $sibSuffix = if (-not [string]::IsNullOrWhiteSpace($prevSib)) { " (After=$prevSib)" } else { '' }
                $lines.Add("Parent: $parentName$sibSuffix")
                if ($null -ne $tree) {
                    Emit-FormControlTree -Node $tree -Output $lines -MarkMatches $hasFilter
                }
            }
        }
        if (-not $emittedAny) {
            $lines.Add('  (no matching extension controls)')
        }
    }

    return @($lines)
}

Export-ModuleMember -Function @(
    'Count-FormControlsRecursive'
    'Build-FormControlNode'
    'Emit-FormControlTree'
    'Get-XppFormControls'
)
