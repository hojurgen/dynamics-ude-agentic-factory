<#
.SYNOPSIS
  Downloads and extracts the reference metadata that matches a unified developer environment (UDE).
.DESCRIPTION
  Does what Visual Studio's Power Platform Tools do on "Download Dynamics 365 FinOps assets", without Visual Studio:
  1. Reads the environment's finance and operations application version from its Dataverse organization.
  2. Asks the Power Platform developer tools service for time-limited download links and downloads the assets to
     %LOCALAPPDATA%\Microsoft\Dynamics365\<ApplicationVersion> (the folder Learn documents).
  3. Unblocks the files, verifies every archive file's presence and length in PackagesLocalDirectory,
     and extracts missing or incomplete files. A nonempty directory is not proof of completion.
  It does not create a metadata configuration, restore the cross-reference database or install the Visual Studio
  extension; the IDE does that. Download links are never printed.
  Sign in first with `az login` (the account needs the System Administrator role in the environment).
  Layout: https://learn.microsoft.com/power-platform/developer/unified-experience/finance-operations-install-config-tools#extract-system-metadata
  UNVERIFIED: the Dataverse message msprov_getfinopsapplicationdetails and the developer tools service endpoint are
  undocumented; they are the calls Power Platform Tools make (as reimplemented by the F&O Studio extension).
.PARAMETER DataverseUrl
  The UDE's Dataverse URL, for example https://<org>.crm.dynamics.com (pac env list shows it).
.PARAMETER IncludeCrossReference
  Also download DYNAMICSXREFDB.bak (about 7 GB), needed only for the IDE's cross-reference database.
.PARAMETER IncludeVsix
  Also download Microsoft.Dynamics.FinOps.ToolsVS2022.vsix (Visual Studio only).
.PARAMETER Force
  Download again even when a file of the expected size exists, and re-extract.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$DataverseUrl,
    [switch]$IncludeCrossReference,
    [switch]$IncludeVsix,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
$dv = $DataverseUrl.TrimEnd('/')
if ($dv -notmatch '^https://[^/]+\.dynamics\.com$') { throw "DataverseUrl must look like https://<org>.crm.dynamics.com, got '$DataverseUrl'." }
if (-not (Get-Command az -ErrorAction SilentlyContinue)) { throw 'Azure CLI (az) is required; sign in with az login.' }
if (-not (Get-Command curl.exe -ErrorAction SilentlyContinue)) { throw 'curl.exe is required (part of Windows 10 and later).' }

$token = az account get-access-token --resource "$dv/" --query accessToken -o tsv
if ($LASTEXITCODE -or -not $token) { throw "No token for $dv. Run az login with an account that can access the environment." }

# 1. Application version
$headers = @{ Authorization = "Bearer $token"; Accept = 'application/json'; 'OData-Version' = '4.0'; 'OData-MaxVersion' = '4.0' }
$api = "$dv/api/data/v9.2"
try {
    $details = Invoke-RestMethod -Method Post -Headers $headers -ContentType 'application/json' -Body '{}' "$api/msprov_getfinopsapplicationdetails"
} catch {
    $details = Invoke-RestMethod -Headers $headers "$api/msprov_getfinopsapplicationdetails()"
}
$version = $details.applicationversion
if ($details.applicationdeploymenttype -ne 'OnlineDev') { throw "Not a unified developer environment (deployment type '$($details.applicationdeploymenttype)')." }
if ($version -notmatch '^\d+\.\d+\.\d+\.\d+$') { throw "Unexpected application version '$version'." }
Write-Host "Application $version, platform $($details.platformversion), state $($details.finopsenvironmentstate)"

$folder = Join-Path $env:LOCALAPPDATA "Microsoft\Dynamics365\$version"
New-Item -ItemType Directory -Force -Path $folder | Out-Null

# 2. Assets
$assets = @(@{ Resource = 'systemmetadata'; File = 'PackagesLocalDirectory.zip' })
if ($IncludeVsix) { $assets += @{ Resource = 'finopsvsix22'; File = 'Microsoft.Dynamics.FinOps.ToolsVS2022.vsix' } }
if ($IncludeCrossReference) { $assets += @{ Resource = 'crossreference'; File = 'DYNAMICSXREFDB.bak' } }

foreach ($a in $assets) {
    $serviceHeaders = @{ Authorization = "Bearer $token"; dataverseEnvironmentUri = "$dv/"; CorrelationId = [guid]::NewGuid().ToString(); Accept = 'application/json' }
    $link = "$(Invoke-RestMethod -Headers $serviceHeaders "https://developertools.powerplatform.microsoft.com/api/clientmetadata/$($a.Resource)?version=$($version -replace '\.', '-')")".Trim('"')
    $length = (Invoke-WebRequest -Method Head -Uri $link -UseBasicParsing).Headers['Content-Length']
    $expected = [int64]"$($length | Select-Object -First 1)"
    $target = Join-Path $folder $a.File
    if (-not $Force -and (Test-Path $target) -and (Get-Item $target).Length -eq $expected) {
        Write-Host "$($a.File): already downloaded"
    } else {
        Write-Host ("{0}: downloading {1:N2} GB" -f $a.File, ($expected / 1GB))
        & curl.exe -s -S -f -L --retry 3 -o $target $link
        if ($LASTEXITCODE) { throw "Download of $($a.File) failed (curl exit $LASTEXITCODE)." }
        if ((Get-Item $target).Length -ne $expected) { throw "$($a.File) is incomplete." }
    }
    Unblock-File -Path $target
}

# 3. Extract
$pld = Join-Path $folder 'PackagesLocalDirectory'
& (Join-Path $PSScriptRoot 'Expand-UdeMetadata.ps1') `
    -ArchivePath (Join-Path $folder 'PackagesLocalDirectory.zip') -DestinationPath $pld -Force:$Force | Out-Null

$packages = @(Get-ChildItem $pld -Directory).Count
Write-Host "$packages packages in $pld"
Write-Host "Set D365_REF_METADATA=$pld in .env.local"
[pscustomobject]@{ ApplicationVersion = $version; PlatformVersion = $details.platformversion; PackagesLocalDirectory = $pld; Packages = $packages }
