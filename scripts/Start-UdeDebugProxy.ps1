<#
.SYNOPSIS
  Starts Microsoft.Dynamics.AX.DebuggerProxy.exe against the active .env.local Sandbox UDE.
.DESCRIPTION
  Used as VS Code's debug pipeTransport/adapter for licensed `vsdbg` X++ remote debugging
  without requiring Visual Studio or any third-party X++ VS Code extension.
  Reads FNO_BASE_URL, DATAVERSE_URL, and D365_REF_METADATA from git-ignored .env.local,
  auto-extracts DebuggerProxy/ from Microsoft.Dynamics.FinOps.ToolsVS2022.vsix if needed,
  acquires a fresh Entra ID token for DATAVERSE_URL via `az`, and execs DebuggerProxy.exe.
#>
[CmdletBinding()]
param(
    [string]$Aos = 'aos1',
    [int]$Port = 5119
)

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Path $PSScriptRoot -Parent
$envFile = Join-Path $repoRoot '.env.local'

if (Test-Path $envFile) {
    Get-Content $envFile | ForEach-Object {
        $t = $_.Trim()
        if ($t -and -not $t.StartsWith('#') -and $t -match '^([A-Za-z0-9_]+)=(.*)$') {
            $k = $matches[1]
            $v = $matches[2].Trim().Trim('"').Trim("'")
            if (-not (Get-Item -Path "env:$k" -ErrorAction SilentlyContinue).Value) {
                Set-Item -Path "env:$k" -Value $v
            }
        }
    }
}

if (-not $env:FNO_BASE_URL -or -not $env:DATAVERSE_URL -or -not $env:D365_REF_METADATA) {
    throw "FNO_BASE_URL, DATAVERSE_URL, and D365_REF_METADATA must be set in .env.local."
}

$versionRoot = Split-Path -Path (Resolve-Path $env:D365_REF_METADATA) -Parent
$proxyDir = Join-Path $versionRoot 'DebuggerProxy'
$proxyExe = Join-Path $proxyDir 'Microsoft.Dynamics.AX.DebuggerProxy.exe'
$vsixPath = Join-Path $versionRoot 'Microsoft.Dynamics.FinOps.ToolsVS2022.vsix'

if (-not (Test-Path $proxyExe)) {
    if (-not (Test-Path $vsixPath)) {
        throw "DebuggerProxy not found. Download FinOps Tools VSIX via: pwsh scripts\Get-UdeMetadata.ps1 -DataverseUrl <url> -IncludeVsix"
    }
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    New-Item -ItemType Directory -Force -Path $proxyDir | Out-Null
    $zip = [System.IO.Compression.ZipFile]::OpenRead($vsixPath)
    try {
        foreach ($entry in $zip.Entries) {
            if ($entry.FullName -like 'DebuggerProxy/*' -and -not $entry.FullName.EndsWith('/')) {
                $rel = $entry.FullName.Substring('DebuggerProxy/'.Length)
                $outPath = Join-Path $proxyDir $rel
                $outDir = Split-Path -Path $outPath -Parent
                if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Force -Path $outDir | Out-Null }
                [System.IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $outPath, $true)
            }
        }
    } finally {
        $zip.Dispose()
    }
}

$fnoHost = ([uri]$env:FNO_BASE_URL.TrimEnd('/')).Host
$dvResource = $env:DATAVERSE_URL.TrimEnd('/')
$token = (& az account get-access-token --resource $dvResource --query accessToken -o tsv).Trim()
if (-not $token) {
    throw "Failed to acquire Entra ID token for Dataverse UDE. Run 'az login' first."
}

& $proxyExe --port $Port --remoteProxyHost $fnoHost --aos $Aos --VSVersion vsdbg --accessToken $token
exit $LASTEXITCODE
