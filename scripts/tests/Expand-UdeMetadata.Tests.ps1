$scriptPath = Join-Path $PSScriptRoot '..\Expand-UdeMetadata.ps1'
Add-Type -AssemblyName System.IO.Compression, System.IO.Compression.FileSystem

function New-TestArchive([string]$Path, [hashtable]$Files) {
    $zip = [System.IO.Compression.ZipFile]::Open($Path, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($name in $Files.Keys) {
            $writer = [System.IO.StreamWriter]::new($zip.CreateEntry($name).Open())
            try { $writer.Write($Files[$name]) } finally { $writer.Dispose() }
        }
    } finally { $zip.Dispose() }
}

Describe 'UDE metadata extraction completion' {
    BeforeEach {
        $case = Join-Path $TestDrive ([guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Path $case | Out-Null
        $archive = Join-Path $case 'PackagesLocalDirectory.zip'
        $destination = Join-Path $case 'PackagesLocalDirectory'
        $firstFile = Join-Path $destination 'PackageA\AxClass\First.xml'
        $secondFile = Join-Path $destination 'PackageB\Descriptor\Second.xml'
        $contents = @{
            'PackageA/AxClass/First.xml' = '<class>complete</class>'
            'PackageB/Descriptor/Second.xml' = '<model>complete</model>'
        }
        New-TestArchive $archive $contents
    }

    It 'repairs an interrupted extraction even when a package directory already exists' {
        New-Item -ItemType Directory -Path (Split-Path $firstFile) -Force | Out-Null
        [System.IO.File]::WriteAllText($firstFile, $contents['PackageA/AxClass/First.xml'])
        { & $scriptPath -ArchivePath $archive -DestinationPath $destination -VerifyOnly } | Should Throw 'incomplete'

        $result = & $scriptPath -ArchivePath $archive -DestinationPath $destination

        $result.Files | Should Be 2
        $result.Extracted | Should Be 1
        [System.IO.File]::ReadAllText($secondFile) | Should Be $contents['PackageB/Descriptor/Second.xml']
        (& $scriptPath -ArchivePath $archive -DestinationPath $destination -VerifyOnly).Extracted | Should Be 0
    }

    It 'repairs a truncated file but leaves complete and unrelated files alone' {
        & $scriptPath -ArchivePath $archive -DestinationPath $destination | Out-Null
        $unchanged = [System.IO.File]::GetLastWriteTimeUtc($secondFile)
        [System.IO.File]::WriteAllText($firstFile, '<class>')
        $unrelated = Join-Path $destination 'keep.txt'
        [System.IO.File]::WriteAllText($unrelated, 'existing local file')

        $result = & $scriptPath -ArchivePath $archive -DestinationPath $destination

        $result.Extracted | Should Be 1
        [System.IO.File]::ReadAllText($firstFile) | Should Be $contents['PackageA/AxClass/First.xml']
        [System.IO.File]::GetLastWriteTimeUtc($secondFile) | Should Be $unchanged
        [System.IO.File]::ReadAllText($unrelated) | Should Be 'existing local file'
        (& $scriptPath -ArchivePath $archive -DestinationPath $destination).Extracted | Should Be 0
    }

    It 'extracts a fresh archive and permits Force to replace same-length contents' {
        (& $scriptPath -ArchivePath $archive -DestinationPath $destination).Extracted | Should Be 2
        [System.IO.File]::WriteAllText($firstFile, ('x' * $contents['PackageA/AxClass/First.xml'].Length))

        $result = & $scriptPath -ArchivePath $archive -DestinationPath $destination -Force

        $result.Extracted | Should Be 2
        [System.IO.File]::ReadAllText($firstFile) | Should Be $contents['PackageA/AxClass/First.xml']
        @(Get-ChildItem -LiteralPath $destination -Filter '.ude-extract-*.tmp' -Recurse).Count | Should Be 0
    }

    It 'rejects a corrupt archive without touching existing files' {
        [System.IO.File]::WriteAllText($archive, 'interrupted archive download')
        New-Item -ItemType Directory -Path $destination | Out-Null
        $unrelated = Join-Path $destination 'keep.txt'
        [System.IO.File]::WriteAllText($unrelated, 'preserve')

        { & $scriptPath -ArchivePath $archive -DestinationPath $destination } | Should Throw 'Central Directory'

        [System.IO.File]::ReadAllText($unrelated) | Should Be 'preserve'
    }

    It 'restores empty archive directories as well as files' {
        $withDirectory = Join-Path $case 'with-directory.zip'
        New-TestArchive $withDirectory @{ 'Package/Empty/' = ''; 'Package/Descriptor/Model.xml' = '<model />' }

        $result = & $scriptPath -ArchivePath $withDirectory -DestinationPath $destination

        $result.Extracted | Should Be 1
        Test-Path -LiteralPath (Join-Path $destination 'Package\Empty') -PathType Container | Should Be $true
        Remove-Item -LiteralPath (Join-Path $destination 'Package\Empty')
        { & $scriptPath -ArchivePath $withDirectory -DestinationPath $destination -VerifyOnly } | Should Throw 'incomplete'
        (& $scriptPath -ArchivePath $withDirectory -DestinationPath $destination).CreatedDirectories | Should Be 1
    }

    It 'fails rather than moving a temporary file into a conflicting directory' {
        New-Item -ItemType Directory -Path $firstFile -Force | Out-Null

        { & $scriptPath -ArchivePath $archive -DestinationPath $destination } | Should Throw 'conflicts'

        Test-Path -LiteralPath $firstFile -PathType Container | Should Be $true
        @(Get-ChildItem -LiteralPath $firstFile -Force).Count | Should Be 0
    }

    It 'rejects traversal entries before extracting any files' {
        $unsafeArchive = Join-Path $case 'unsafe.zip'
        New-TestArchive $unsafeArchive @{ 'Package/Safe.xml' = 'safe'; '../escape.xml' = 'unsafe' }

        { & $scriptPath -ArchivePath $unsafeArchive -DestinationPath $destination } | Should Throw 'outside'

        Test-Path -LiteralPath (Join-Path $case 'escape.xml') | Should Be $false
        Test-Path -LiteralPath $destination | Should Be $false
    }
}
