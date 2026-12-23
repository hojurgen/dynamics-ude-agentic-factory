<#
.SYNOPSIS
  Read-only structured extractor for Dynamics 365 F&O X++ reference and custom metadata XML files.
.DESCRIPTION
  Inspects X++ metadata under D365_REF_METADATA and D365_CUSTOM_METADATA without ever modifying
  reference metadata. Enforces a hard stdout line and byte budget so large elements (tables, forms,
  classes, and multi-megabyte SSRS reports) stay concise and safe for agent and terminal use.

  Supported modes:
    - Outline    : Element summary, scalar properties, section counts, AxReport datasets/designs
                   (streaming XmlReader that skips RDL <Text> blobs), and existing extension count.
    - Schema     : Compact 1-line fields, field groups, indexes, and relations for tables/entities/
                   table extensions, or values/properties for enums and EDTs.
    - Methods    : Compact method signatures from companion XppMetadata (falling back to source XML),
                   with visibility, static/final/display/edit modifiers, attributes, -Filter, and
                   -WrappableOnly.
    - Method     : Exact 1-based XML line range and CDATA source body for one -Member (including
                   Declaration / classDeclaration).
    - Controls   : Form DataSources and indented control tree up to -MaxDepth; preserves full
                   ancestor chain when -Filter is provided.
    - Extensions : Discovers Ax*Extension XML files and [ExtensionOf(...(<Element>))] CoC classes
                   across reference and custom metadata (excluding bin, XppMetadata,
                   AxIgnoreDiagnosticList, and AxReport).
.PARAMETER Mode
  Extraction mode: Outline, Schema, Methods, Method, Controls, or Extensions.
.PARAMETER Element
  Element name (e.g. SalesTable, CustTable, SalesInvoice) or relative/full path inside
  D365_REF_METADATA or D365_CUSTOM_METADATA.
.PARAMETER Type
  Optional element folder type (e.g. AxTable, AxClass, AxForm, AxEdt, AxEnum, AxDataEntityView,
  AxReport, AxQuery, AxTableExtension, AxFormExtension) to disambiguate same-named elements.
.PARAMETER Member
  Method or Declaration name (required when -Mode Method). Also accepts -MethodName alias.
.PARAMETER Filter
  Optional wildcard filter (e.g. *Credit*, *validate*, *Blocked*) for Schema, Methods, Controls,
  and Extensions modes.
.PARAMETER WrappableOnly
  When -Mode Methods is used, keeps only Public/Protected non-delegate methods that are wrappable
  via Chain of Command (excludes [Wrappable(false)] and final methods unless explicitly marked
  [Wrappable(true)]; preserves static methods).
.PARAMETER MaxDepth
  Maximum form control tree nesting depth for -Mode Controls. Defaults to 5.
.PARAMETER MaxLines
  Hard stdout line cap. Defaults to 150.
.PARAMETER MaxBytes
  Hard stdout UTF-8 byte cap. Defaults to 12288 (12 KB). Automatically scales up to 48 KB when
  -MaxLines > 150 and -MaxBytes is not explicitly specified.
.PARAMETER RefMetadata
  Path to reference metadata (PackagesLocalDirectory). Defaults to D365_REF_METADATA from
  environment or .env.local.
.PARAMETER CustomMetadata
  Path to custom metadata root. Defaults to D365_CUSTOM_METADATA from environment or .env.local.
.PARAMETER EnvFile
  Path to the local environment file. Defaults to .env.local at the repository root.
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Outline -Element SalesTable -Type AxTable
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Methods -Element SalesTable -Type AxTable -Filter "*validate*" -WrappableOnly
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Method -Element CustTable -Type AxTable -Member validateWrite
.EXAMPLE
  pwsh -NoProfile -File scripts\Get-XppMetadataView.ps1 -Mode Controls -Element CustTable -Type AxForm -Filter "*Blocked*"
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Outline', 'Schema', 'Methods', 'Method', 'Controls', 'Extensions')]
    [string]$Mode,

    [Parameter(Mandatory)]
    [string]$Element,

    [string]$Type,
    [Alias('MethodName')]
    [string]$Member,
    [string]$Filter,
    [switch]$WrappableOnly,
    [int]$MaxDepth = 5,
    [int]$MaxLines = 150,
    [int]$MaxBytes = 12288,
    [string]$RefMetadata,
    [string]$CustomMetadata,
    [string]$EnvFile = (Join-Path (Split-Path $PSScriptRoot -Parent) '.env.local')
)

$ErrorActionPreference = 'Stop'

$script:XppMetadataLibDir = Join-Path $PSScriptRoot 'lib\XppMetadata'
$script:XppMetadataModules = @(
    'Common.psm1'
    'Discovery.psm1'
    'FormControlsView.psm1'
    'SchemaView.psm1'
    'MethodView.psm1'
)

foreach ($moduleFile in $script:XppMetadataModules) {
    $modulePath = Join-Path $script:XppMetadataLibDir $moduleFile
    if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
        throw "Required X++ metadata module not found: '$modulePath'."
    }
    Import-Module -Name $modulePath -Force -DisableNameChecking
}

function Invoke-XppMetadataView {
    param(
        [Parameter(Mandatory)][ValidateSet('Outline', 'Schema', 'Methods', 'Method', 'Controls', 'Extensions')][string]$Mode,
        [Parameter(Mandatory)][string]$Element,
        [string]$Type,
        [Alias('MethodName')][string]$Member,
        [string]$Filter,
        [switch]$WrappableOnly,
        [int]$MaxDepth = 5,
        [int]$MaxLines = 150,
        [int]$MaxBytes = 12288,
        [bool]$MaxBytesExplicit = $false,
        [string]$RefMetadata,
        [string]$CustomMetadata,
        [string]$EnvFile
    )

    $cfg = Resolve-XppMetadataConfig `
        -EnvFilePath $EnvFile `
        -RefMetadataPath $RefMetadata `
        -CustomMetadataPath $CustomMetadata

    if (-not [string]::IsNullOrWhiteSpace($Filter) -and $Filter -notmatch '[\*\?\[\]]') {
        $Filter = "*$Filter*"
    }

    $effectiveMaxBytes = $MaxBytes
    if (-not $MaxBytesExplicit -and $MaxLines -gt 150) {
        $effectiveMaxBytes = [math]::Min(49152, [math]::Max($MaxBytes, $MaxLines * 100))
    }

    $rawLines = $null
    if ($Mode -eq 'Extensions') {
        $elemName = $Element
        if (($Element.IndexOf('\') -ge 0) -or ($Element.IndexOf('/') -ge 0) -or $Element.EndsWith('.xml', [System.StringComparison]::OrdinalIgnoreCase)) {
            $resolved = Resolve-XppElementFile -Element $Element -Type $Type -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata
            $elemName = $resolved.ElementName
        }
        $rawLines = Find-XppExtensions -ElementName $elemName -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata -Filter $Filter
    } else {
        $resolved = Resolve-XppElementFile -Element $Element -Type $Type -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata
        switch ($Mode) {
            'Outline'  { $rawLines = Get-XppOutline -Resolved $resolved -RefMetadata $cfg.RefMetadata -CustomMetadata $cfg.CustomMetadata }
            'Schema'   { $rawLines = Get-XppSchema -Resolved $resolved -Filter $Filter }
            'Methods'  { $rawLines = Get-XppMethods -Resolved $resolved -Filter $Filter -WrappableOnly:$WrappableOnly }
            'Method'   { $rawLines = Get-XppMethodBody -Resolved $resolved -Member $Member }
            'Controls' { $rawLines = Get-XppFormControls -Resolved $resolved -MaxDepth $MaxDepth -Filter $Filter }
        }
    }

    return (Format-BoundedOutput -Lines $rawLines -MaxLines $MaxLines -MaxBytes $effectiveMaxBytes)
}

if ($MyInvocation.InvocationName -ne '.') {
    $out = Invoke-XppMetadataView `
        -Mode $Mode `
        -Element $Element `
        -Type $Type `
        -Member $Member `
        -Filter $Filter `
        -WrappableOnly:$WrappableOnly `
        -MaxDepth $MaxDepth `
        -MaxLines $MaxLines `
        -MaxBytes $MaxBytes `
        -MaxBytesExplicit ($PSBoundParameters.ContainsKey('MaxBytes')) `
        -RefMetadata $RefMetadata `
        -CustomMetadata $CustomMetadata `
        -EnvFile $EnvFile

    foreach ($line in $out) {
        Write-Output $line
    }
}