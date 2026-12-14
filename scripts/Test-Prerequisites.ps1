<#
.SYNOPSIS
  Checks local prerequisites for the X++ software factory and detects UDE metadata.
.DESCRIPTION
  Read-only. Never reads secrets: from UDE tool configs it reads only FrameworkDirectory and ModelStoreFolder.
  UNVERIFIED: the XPPConfig JSON files are an undocumented tooling artifact; their keys may change.
.PARAMETER Json
  Emit machine-readable JSON (used by the setup-workspace skill).
#>
[CmdletBinding()]
param([switch]$Json)

$ErrorActionPreference = 'Continue'
$results = New-Object System.Collections.Generic.List[object]

function Add-Check([string]$Name, [string]$Status, [string]$Detail) {
    $results.Add([pscustomobject]@{ Check = $Name; Status = $Status; Detail = $Detail })
}

function Get-Cmd([string]$Name) { Get-Command $Name -ErrorAction SilentlyContinue | Select-Object -First 1 }

# Windows
$isWin = $env:OS -eq 'Windows_NT'
Add-Check 'Windows' ($(if ($isWin) { 'Pass' } else { 'Fail' })) ([System.Environment]::OSVersion.VersionString)

# VS Code >= 1.101
$code = Get-Cmd 'code'
if ($code) {
    $ver = ((& code --version 2>$null) | Select-Object -First 1)
    $ok = $ver -and ([version]($ver -replace '[^\d\.]', '') -ge [version]'1.101')
    Add-Check 'VS Code 1.101+' ($(if ($ok) { 'Pass' } else { 'Fail' })) "$ver"
} else {
    Add-Check 'VS Code 1.101+' 'Fail' "'code' not on PATH"
}

# Built-in Dynamics UDE Studio (Agents window extension, replaces MNazmi.xpp-vscode prerequisite per ADR 0006)
$repoRoot = Split-Path $PSScriptRoot -Parent
$canvasEntry = Join-Path $repoRoot '.github\extensions\dynamics-ude-studio\extension.mjs'
$hasCanvas = Test-Path -LiteralPath $canvasEntry
Add-Check 'Dynamics UDE Studio' ($(if ($hasCanvas) { 'Pass' } else { 'Fail' })) ($(if ($hasCanvas) { '.github\extensions\dynamics-ude-studio\extension.mjs' } else { 'missing .github\extensions\dynamics-ude-studio\extension.mjs' }))

# Tools
foreach ($t in @(
    @{ N = 'git'; Args = '--version' },
    @{ N = 'rg'; Args = '--version' },
    @{ N = 'gh'; Args = '--version' },
    @{ N = 'pac'; Args = 'help' })) {
    $c = Get-Cmd $t.N
    if ($c) {
        $line = (& $t.N $t.Args 2>&1 | Select-Object -First 1)
        Add-Check $t.N 'Pass' "$line"
    } else { Add-Check $t.N 'Fail' 'not found on PATH' }
}

# Node >= 22.18 (Copilot Studio MCP server engine requirement)
$node = Get-Cmd 'node'
if ($node) {
    $nv = (& node --version).TrimStart('v')
    Add-Check 'Node 22.18+' ($(if ([version]$nv -ge [version]'22.18.0') { 'Pass' } else { 'Fail' })) "v$nv"
} else { Add-Check 'Node 22.18+' 'Fail' 'not found' }

# SQL LocalDB (cross-reference database server is (localdb)\.)
$ldb = Get-Cmd 'sqllocaldb'
if ($ldb) { Add-Check 'SQL LocalDB' 'Pass' ((& sqllocaldb i 2>&1) -join ', ') } else { Add-Check 'SQL LocalDB' 'Fail' 'sqllocaldb not found' }

# Disk: 16 GB free needed for the UDE metadata download
$drive = (Get-Item $env:LOCALAPPDATA).PSDrive
$freeGb = [math]::Round($drive.Free / 1GB, 1)
Add-Check 'Free disk >= 16 GB' ($(if ($freeGb -ge 16) { 'Pass' } else { 'Fail' })) "$freeGb GB on $($drive.Name):"

# UDE metadata folders with extracted models
$root = Join-Path $env:LOCALAPPDATA 'Microsoft\Dynamics365'
$metadata = @()
if (Test-Path $root) {
    foreach ($d in Get-ChildItem $root -Directory -ErrorAction SilentlyContinue | Where-Object Name -match '^\d+\.\d+\.\d+\.\d+$') {
        $pld = Join-Path $d.FullName 'PackagesLocalDirectory'
        $n = if (Test-Path $pld) { (Get-ChildItem $pld -Directory -ErrorAction SilentlyContinue).Count } else { 0 }
        $metadata += [pscustomobject]@{ Version = $d.Name; Path = $pld; Packages = $n; Extracted = ($n -gt 0) }
    }
}
$extracted = @($metadata | Where-Object Extracted)
Add-Check 'UDE reference metadata' ($(if ($extracted) { 'Pass' } else { 'Fail' })) ($(if ($extracted) { "$($extracted.Count) extracted version(s)" } else { 'run scripts\Get-UdeMetadata.ps1 -DataverseUrl <url>' }))

# UDE tool configs: only two non-secret keys are read
$configs = @()
$cfgDir = Join-Path $root 'XPPConfig'
if (Test-Path $cfgDir) {
    foreach ($f in Get-ChildItem $cfgDir -Filter '*.json' -File -ErrorAction SilentlyContinue) {
        try {
            $j = Get-Content $f.FullName -Raw | ConvertFrom-Json
            $configs += [pscustomobject]@{ Name = $f.BaseName; FrameworkDirectory = $j.FrameworkDirectory; ModelStoreFolder = $j.ModelStoreFolder }
        } catch { }
    }
}

$out = [pscustomobject]@{ Checks = $results; MetadataFolders = $metadata; ToolConfigs = $configs }
if ($Json) { $out | ConvertTo-Json -Depth 5 } else {
    $results | Format-Table -AutoSize
    'Metadata folders:'; $metadata | Format-Table -AutoSize
    'Tool configs (FrameworkDirectory, ModelStoreFolder only):'; $configs | Format-Table -AutoSize
}
if ($results | Where-Object Status -eq 'Fail') { exit 1 } else { exit 0 }
