<#
.SYNOPSIS
  Synchronizes the 4-part release version across unpacked Dataverse Solution.xml and F&O AxModelInfo descriptors.
.DESCRIPTION
  Ensures Power Platform managed solution upgrades (`Major.Minor.Build.Revision` in `Solution.xml`, per
  https://learn.microsoft.com/power-platform/alm/update-solutions-alm#create-a-solution-patch) and Dynamics 365 F&O
  X++ models (`VersionMajor/Minor/Build/Revision` in `Descriptor\*.xml`) ship under one monotonically increasing
  4-part version per Release, paired with annotated git tag `rel/<ReleaseId>`.
.PARAMETER ReleaseId
  Release identifier (e.g. `R-2026-01`, `R-2026.02-1`, or SemVer `v1.2.0`).
.PARAMETER Version
  Optional explicit 4-part version (`Major.Minor.Build.Revision`). Derived automatically from `-ReleaseId` when omitted.
.PARAMETER WorkspaceRoot
  Repository root directory (defaults to parent of `scripts\`).
.PARAMETER DryRun
  Compute and print planned version updates without modifying any files.
.EXAMPLE
  pwsh -NoProfile -File scripts\Set-ReleaseVersion.ps1 -ReleaseId R-2026-01 -DryRun
#>
[CmdletBinding()]
param(
    [string]$ReleaseId = '',
    [string]$Version = '',
    [string]$WorkspaceRoot = '',
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'

function Resolve-ReleaseFourPartVersion {
    param(
        [Parameter(Mandatory)][string]$ReleaseId,
        [string]$Version = ''
    )

    $cleanId = $ReleaseId.Trim()
    if ([string]::IsNullOrWhiteSpace($cleanId) -or $cleanId -notmatch '^[A-Za-z0-9._-]+$') {
        throw "Invalid ReleaseId '$ReleaseId'. Use letters, digits, dots, hyphens, or underscores (e.g. R-2026-01)."
    }

    $parts = $null
    if (-not [string]::IsNullOrWhiteSpace($Version)) {
        if ($Version.Trim() -notmatch '^(\d+)\.(\d+)\.(\d+)\.(\d+)$') {
            throw "Explicit -Version '$Version' must be a 4-part numeric version (Major.Minor.Build.Revision)."
        }
        $parts = @([int]$Matches[1], [int]$Matches[2], [int]$Matches[3], [int]$Matches[4])
    } elseif ($cleanId -match '^[Rr][-_.]?(\d{4})[-_.](\d{1,2})(?:[-_.](\d{1,4}))?(?:[-_.](\d{1,4}))?$') {
        $parts = @(
            [int]$Matches[1],
            [int]$Matches[2],
            $(if ($Matches[3]) { [int]$Matches[3] } else { 0 }),
            $(if ($Matches[4]) { [int]$Matches[4] } else { 0 })
        )
    } elseif ($cleanId -match '^[Vv]?(\d+)\.(\d+)\.(\d+)(?:\.(\d+))?$') {
        $parts = @(
            [int]$Matches[1],
            [int]$Matches[2],
            [int]$Matches[3],
            $(if ($Matches[4]) { [int]$Matches[4] } else { 0 })
        )
    } else {
        throw "Cannot derive a 4-part numeric version from ReleaseId '$cleanId'. Pass -Version <Major.Minor.Build.Revision> explicitly."
    }

    foreach ($n in $parts) {
        if ($n -lt 0 -or $n -gt 65535) {
            throw "Version segment '$n' is out of the valid 0..65535 range for Dataverse/F&O 4-part versions."
        }
    }

    return [pscustomobject]@{
        ReleaseId = $cleanId
        TagName   = "rel/$cleanId"
        Version   = "$($parts[0]).$($parts[1]).$($parts[2]).$($parts[3])"
        Major     = $parts[0]
        Minor     = $parts[1]
        Build     = $parts[2]
        Revision  = $parts[3]
    }
}

function Set-ReleaseVersionFiles {
    param(
        [Parameter(Mandatory)][string]$RepoRoot,
        [Parameter(Mandatory)][string]$ReleaseId,
        [string]$Version = '',
        [switch]$DryRun
    )

    $info = Resolve-ReleaseFourPartVersion -ReleaseId $ReleaseId -Version $Version
    $updated = [System.Collections.Generic.List[object]]::new()

    # Resolve brownfield-aware roots from factory.config.yaml (backwards-compatible defaults)
    $ppRel = 'src\power-platform\solutions'
    $xppRel = 'src\xpp\Metadata'
    $cfgPath = Join-Path $RepoRoot 'factory.config.yaml'
    if (Test-Path -LiteralPath $cfgPath -PathType Leaf) {
        $cfgRaw = Get-Content -LiteralPath $cfgPath -Raw
        if ($cfgRaw -match "(?m)^\s*solutions_root:\s*['""]?([^'""#\r\n]+?)['""]?\s*(?:#.*)?$") { $ppRel = $Matches[1].Trim() -replace '/', '\' }
        if ($cfgRaw -match "(?m)^\s*custom_metadata_path:\s*['""]?([^'""#\r\n]+?)['""]?\s*(?:#.*)?$") { $xppRel = $Matches[1].Trim() -replace '/', '\' }
    }

    # 1. Unpacked Dataverse Solution.xml files (supports both <Sol>/src/Other/Solution.xml and brownfield <Sol>/Other/Solution.xml)
    $ppRoot = if ([System.IO.Path]::IsPathRooted($ppRel)) { $ppRel } else { Join-Path $RepoRoot $ppRel }
    if (Test-Path -LiteralPath $ppRoot -PathType Container) {
        $solFiles = Get-ChildItem -LiteralPath $ppRoot -Directory | ForEach-Object {
            $f1 = Join-Path $_.FullName 'src\Other\Solution.xml'
            $f2 = Join-Path $_.FullName 'Other\Solution.xml'
            if (Test-Path -LiteralPath $f1 -PathType Leaf) { Get-Item -LiteralPath $f1 }
            elseif (Test-Path -LiteralPath $f2 -PathType Leaf) { Get-Item -LiteralPath $f2 }
        }
        foreach ($f in $solFiles) {
            $raw = [System.IO.File]::ReadAllText($f.FullName)
            $oldVer = if ($raw -match '<Version>([^<]+)</Version>') { $Matches[1] } else { '' }
            $newRaw = [regex]::Replace($raw, '(<Version>)[^<]+(</Version>)', "`${1}$($info.Version)`${2}", 1)
            if (-not $DryRun -and $newRaw -cne $raw) {
                [System.IO.File]::WriteAllText($f.FullName, $newRaw, [System.Text.UTF8Encoding]::new($true))
            }
            $updated.Add([pscustomobject]@{
                Kind       = 'DataverseSolution'
                Path       = $f.FullName
                OldVersion = $oldVer
                NewVersion = $info.Version
            })
        }
    }

    # 2. Custom F&O X++ AxModelInfo Descriptor XML files
    $xppRoot = if ([System.IO.Path]::IsPathRooted($xppRel)) { $xppRel } else { Join-Path $RepoRoot $xppRel }
    if (Test-Path -LiteralPath $xppRoot -PathType Container) {
        $descFiles = Get-ChildItem -LiteralPath $xppRoot -Directory | ForEach-Object {
            $d = Join-Path $_.FullName 'Descriptor'
            if (Test-Path -LiteralPath $d -PathType Container) {
                Get-ChildItem -LiteralPath $d -Filter '*.xml' -File
            }
        }
        foreach ($f in $descFiles) {
            $raw = [System.IO.File]::ReadAllText($f.FullName)
            if ($raw -notmatch '<AxModelInfo\b') { continue }
            $oldMaj = if ($raw -match '<VersionMajor>(\d+)</VersionMajor>') { $Matches[1] } else { '0' }
            $oldMin = if ($raw -match '<VersionMinor>(\d+)</VersionMinor>') { $Matches[1] } else { '0' }
            $oldBld = if ($raw -match '<VersionBuild>(\d+)</VersionBuild>') { $Matches[1] } else { '0' }
            $oldRev = if ($raw -match '<VersionRevision>(\d+)</VersionRevision>') { $Matches[1] } else { '0' }
            $oldVer = "$oldMaj.$oldMin.$oldBld.$oldRev"

            $newRaw = $raw
            $newRaw = [regex]::Replace($newRaw, '(<VersionMajor>)\d+(</VersionMajor>)', "`${1}$($info.Major)`${2}", 1)
            $newRaw = [regex]::Replace($newRaw, '(<VersionMinor>)\d+(</VersionMinor>)', "`${1}$($info.Minor)`${2}", 1)
            $newRaw = [regex]::Replace($newRaw, '(<VersionBuild>)\d+(</VersionBuild>)', "`${1}$($info.Build)`${2}", 1)
            $newRaw = [regex]::Replace($newRaw, '(<VersionRevision>)\d+(</VersionRevision>)', "`${1}$($info.Revision)`${2}", 1)

            if (-not $DryRun -and $newRaw -cne $raw) {
                [System.IO.File]::WriteAllText($f.FullName, $newRaw, [System.Text.UTF8Encoding]::new($true))
            }
            $updated.Add([pscustomobject]@{
                Kind       = 'XppModelDescriptor'
                Path       = $f.FullName
                OldVersion = $oldVer
                NewVersion = $info.Version
            })
        }
    }

    return [pscustomobject]@{
        ReleaseId    = $info.ReleaseId
        TagName      = $info.TagName
        Version      = $info.Version
        Major        = $info.Major
        Minor        = $info.Minor
        Build        = $info.Build
        Revision     = $info.Revision
        DryRun       = [bool]$DryRun
        UpdatedFiles = @($updated)
    }
}

if ($MyInvocation.InvocationName -ne '.') {
    if ([string]::IsNullOrWhiteSpace($ReleaseId)) {
        throw 'Specify -ReleaseId (for example: -ReleaseId R-2026-01).'
    }
    $resolvedRoot = if (-not [string]::IsNullOrWhiteSpace($WorkspaceRoot)) {
        $WorkspaceRoot
    } else {
        $scriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) { $PSScriptRoot } else { (Get-Location).Path }
        [System.IO.Path]::GetDirectoryName($scriptDir.TrimEnd('\', '/'))
    }
    $res = Set-ReleaseVersionFiles -RepoRoot $resolvedRoot -ReleaseId $ReleaseId -Version $Version -DryRun:$DryRun
    Write-Host "Release Version Sync ($(if ($res.DryRun) { 'DryRun' } else { 'Applied' }))"
    Write-Host "  ReleaseId : $($res.ReleaseId)"
    Write-Host "  TagName   : $($res.TagName)"
    Write-Host "  Version   : $($res.Version)"
    foreach ($u in $res.UpdatedFiles) {
        Write-Host "  [$($u.Kind)] $($u.OldVersion) -> $($u.NewVersion)  $($u.Path)"
    }
    $res
}
