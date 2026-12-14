<#
.SYNOPSIS
  Verifies or resumes extraction of a downloaded UDE metadata archive.
.DESCRIPTION
  Every archive file must exist with its expected length and every archive directory must exist
  before extraction is considered complete.
  Missing and truncated files are repaired through temporary files; unrelated files are preserved.
  Verification checks paths and lengths, not content hashes. Use -Force to replace same-length files.
.PARAMETER VerifyOnly
  Check all archive files without changing the destination. An incomplete extraction fails.
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$ArchivePath,
    [Parameter(Mandatory)][string]$DestinationPath,
    [switch]$VerifyOnly,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
if ($VerifyOnly -and $Force) { throw 'VerifyOnly and Force cannot be combined.' }

Add-Type -AssemblyName System.IO.Compression.FileSystem
$archiveFile = (Get-Item -LiteralPath $ArchivePath).FullName
$destination = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestinationPath)
$root = [System.IO.Path]::GetFullPath($destination).TrimEnd('\', '/') + [System.IO.Path]::DirectorySeparatorChar
$archive = $null
try {
    $archive = [System.IO.Compression.ZipFile]::OpenRead($archiveFile)
    $files = 0
    $pending = [System.Collections.Generic.List[object]]::new()
    foreach ($entry in $archive.Entries) {
        $relative = $entry.FullName.Replace('/', [System.IO.Path]::DirectorySeparatorChar)
        $target = [System.IO.Path]::GetFullPath([System.IO.Path]::Combine($root, $relative))
        if ([System.IO.Path]::IsPathRooted($relative) -or $relative.Contains(':') -or
            -not $target.StartsWith($root, [System.StringComparison]::OrdinalIgnoreCase)) {
            throw "Archive entry is outside the extraction folder: $($entry.FullName)"
        }
        if (-not $entry.Name) {
            if (-not [System.IO.Directory]::Exists($target)) {
                $pending.Add([pscustomobject]@{ Entry = $entry; Target = $target })
            }
            continue
        }
        $files++
        if ([System.IO.Directory]::Exists($target)) {
            throw "Archive file conflicts with an existing directory: $($entry.FullName)"
        }
        $file = [System.IO.FileInfo]::new($target)
        if ($Force -or -not $file.Exists -or $file.Length -ne $entry.Length) {
            $pending.Add([pscustomobject]@{ Entry = $entry; Target = $target })
        }
    }
    if (-not $files) { throw 'Metadata archive contains no files.' }
    if ($VerifyOnly -and $pending.Count) {
        throw "Metadata extraction is incomplete: $($pending.Count) archive entries are missing or have the wrong length."
    }

    $extractedFiles = 0
    $createdDirectories = 0
    foreach ($item in $pending) {
        $parent = if ($item.Entry.Name) { [System.IO.Path]::GetDirectoryName($item.Target) } else { $item.Target }
        # Refuse existing junctions/symlinks rather than writing outside the metadata tree.
        $directory = [System.IO.DirectoryInfo]::new($parent)
        while ($null -ne $directory) {
            if ($directory.Exists -and ($directory.Attributes -band [System.IO.FileAttributes]::ReparsePoint)) {
                throw "Extraction path contains a reparse point: $($directory.FullName)"
            }
            $directory = $directory.Parent
        }
        [System.IO.Directory]::CreateDirectory($parent) | Out-Null
        if (-not $item.Entry.Name) {
            $createdDirectories++
            continue
        }
        $temporary = Join-Path $parent ('.ude-extract-' + [guid]::NewGuid().ToString('N') + '.tmp')
        try {
            [System.IO.Compression.ZipFileExtensions]::ExtractToFile($item.Entry, $temporary)
            if ([System.IO.FileInfo]::new($temporary).Length -ne $item.Entry.Length) {
                throw "Incomplete extraction of $($item.Entry.FullName)."
            }
            Move-Item -LiteralPath $temporary -Destination $item.Target -Force
            $extractedFiles++
        } finally {
            if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Force }
        }
    }

    Write-Host "Metadata verified: $files files; $extractedFiles extracted; $createdDirectories directories created."
    [pscustomobject]@{
        PackagesLocalDirectory = $destination
        Files = $files
        Extracted = $extractedFiles
        CreatedDirectories = $createdDirectories
    }
} finally {
    if ($null -ne $archive) { $archive.Dispose() }
}
