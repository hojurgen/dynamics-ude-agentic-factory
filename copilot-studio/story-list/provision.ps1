<#
.SYNOPSIS
  Creates (or completes) the SharePoint "Stories" list from schema.json using Microsoft Graph through the Azure CLI.
.DESCRIPTION
  Idempotent: creates the list if missing, otherwise adds only the missing columns.
  Requires an access token for Microsoft Graph with permission to create lists on the target site. No secrets are read or written.
  UNVERIFIED: Graph list-creation behaviour for every column type was only exercised on a test tenant.
.PARAMETER SiteUrl
  Full site URL, e.g. https://<tenant>.sharepoint.com or https://<tenant>.sharepoint.com/sites/<name>.
  Defaults to SHAREPOINT_SITE_URL from .env.local.
.PARAMETER AccessToken
  Optional Microsoft Graph access token with Sites.ReadWrite.All (for example from an app registration).
  Defaults to the signed-in Azure CLI user (`az account get-access-token --resource-type ms-graph`), which may lack list-write scopes.
.PARAMETER WhatIf
  Print the plan without calling Graph for writes.
#>
[CmdletBinding()]
param(
    [string]$SiteUrl,
    [string]$AccessToken,
    [switch]$WhatIf
)

$ErrorActionPreference = 'Stop'
$root = Split-Path (Split-Path $PSScriptRoot -Parent) -Parent
$schemaPath = Join-Path $PSScriptRoot 'schema.json'
$schema = Get-Content $schemaPath -Raw | ConvertFrom-Json

if (-not $SiteUrl) {
    $envFile = Join-Path $root '.env.local'
    if (Test-Path $envFile) {
        $line = Get-Content $envFile | Where-Object { $_ -match '^SHAREPOINT_SITE_URL=(.+)$' } | Select-Object -First 1
        if ($line) { $SiteUrl = ($line -split '=', 2)[1].Trim() }
    }
}
if (-not $SiteUrl) { throw 'Provide -SiteUrl or set SHAREPOINT_SITE_URL in .env.local.' }

if (-not $AccessToken) {
    $AccessToken = (& az account get-access-token --resource-type ms-graph --query accessToken -o tsv 2>&1) | Out-String
    $AccessToken = $AccessToken.Trim()
    if ($LASTEXITCODE -ne 0 -or $AccessToken -notmatch '^eyJ') { throw 'Run az login, or pass -AccessToken.' }
}

function Invoke-Graph([string]$Method, [string]$Path, $Body) {
    $p = @{
        Method  = $Method
        Uri     = "https://graph.microsoft.com/v1.0$Path"
        Headers = @{ Authorization = "Bearer $AccessToken" }
    }
    if ($Body) { $p.Body = ($Body | ConvertTo-Json -Depth 10); $p.ContentType = 'application/json' }
    try { Invoke-RestMethod @p } catch { throw "Graph $Method $Path failed: $($_.ErrorDetails.Message)" }
}

function ConvertTo-GraphColumn($c) {
    $col = [ordered]@{ name = $c.internalName; displayName = $c.displayName }
    switch ($c.type) {
        'Text'     { $col.text = @{} }
        'Note'     { $col.text = @{ allowMultipleLines = $true; textType = 'plain' } }
        'Choice'   { $col.choice = @{ choices = @($c.choices); allowTextEntry = $false; displayAs = 'dropDownMenu' }
                     if ($c.default) { $col.defaultValue = @{ value = $c.default } } }
        'DateTime' { $col.dateTime = @{ format = 'dateTime' } }
        default    { throw "Unsupported column type $($c.type)" }
    }
    return $col
}

$uri = [uri]$SiteUrl
$sitePath = if ($uri.AbsolutePath.Trim('/')) { ':' + $uri.AbsolutePath.TrimEnd('/') } else { '' }
$site = Invoke-Graph GET "/sites/$($uri.Host)$sitePath" $null
"Site: $($site.displayName)"

$lists = Invoke-Graph GET "/sites/$($site.id)/lists?`$select=id,displayName" $null
$existing = $lists.value | Where-Object displayName -eq $schema.list.title | Select-Object -First 1
$columns = @($schema.columns | ForEach-Object { ConvertTo-GraphColumn $_ })

if (-not $existing) {
    "Creating list '$($schema.list.title)' with $($columns.Count) columns"
    if (-not $WhatIf) {
        $body = [ordered]@{ displayName = $schema.list.title; description = $schema.list.description; list = @{ template = 'genericList' }; columns = $columns }
        $created = Invoke-Graph POST "/sites/$($site.id)/lists" $body
        "Created list id $($created.id)"
    }
} else {
    $have = (Invoke-Graph GET "/sites/$($site.id)/lists/$($existing.id)/columns?`$select=name" $null).value.name
    foreach ($col in $columns | Where-Object { $_.name -notin $have }) {
        "Adding column $($col.name)"
        if (-not $WhatIf) { Invoke-Graph POST "/sites/$($site.id)/lists/$($existing.id)/columns" $col | Out-Null }
    }
    "List exists; columns reconciled."
}
