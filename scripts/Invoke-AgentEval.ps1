<#
.SYNOPSIS
  Lightweight, deterministic Agent Evaluation Harness for Dynamics 365 F&O and Power Platform golden tasks.
.DESCRIPTION
  Compares AI models or skill versions against repeatable synthetic golden tasks under evals\golden-tasks\
  using pure deterministic grading with zero external or paid dependencies.
  Supports three workflows:
  1. -List: list available golden tasks and their rubric weights.
  2. -TaskId <id> -SubmissionPath <dir>: grade a candidate output directory against the task rubric and
     optionally emit JSON (-Json) or save a report file (-OutReport).
  3. -CompareReports <r1.json>,<r2.json>: render a side-by-side model/skill comparison scoreboard.
.PARAMETER List
  List all golden tasks found under TasksPath.
.PARAMETER TaskId
  Golden task ID (e.g. GT-01) or slug to grade.
.PARAMETER SubmissionPath
  Candidate workspace or output directory to grade against TaskId.
.PARAMETER ModelLabel
  Label identifying the model being evaluated (e.g. "claude-sonnet", "gpt-5"). Defaults to "unlabeled".
.PARAMETER SkillVersion
  Optional skill or prompt version tag (e.g. "v1", "v2") for comparing skill iterations.
.PARAMETER CompareReports
  Two or more JSON report paths generated via -OutReport to compare side-by-side.
.PARAMETER TasksPath
  Path to the golden tasks directory (containing *.task.json) or a single JSON task catalog file.
  Defaults to <repo>\evals\golden-tasks.
.PARAMETER OutReport
  Optional file path where the JSON grade report is written.
.PARAMETER Json
  Emit machine-readable JSON to stdout.
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-AgentEval.ps1 -List
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-AgentEval.ps1 -TaskId GT-01 -SubmissionPath .\runs\model-a\GT-01 -ModelLabel "model-a" -OutReport .\runs\model-a-GT-01.json
.EXAMPLE
  pwsh -NoProfile -File scripts\Invoke-AgentEval.ps1 -CompareReports .\runs\model-a-GT-01.json,.\runs\model-b-GT-01.json
#>
[CmdletBinding()]
param(
    [switch]$List,
    [string]$TaskId = '',
    [string]$SubmissionPath = '',
    [string]$ModelLabel = 'unlabeled',
    [string]$SkillVersion = '',
    [string[]]$CompareReports = @(),
    [string]$TasksPath = '',
    [string]$OutReport = '',
    [switch]$Json
)

$ErrorActionPreference = 'Stop'

$_evalScriptDir = if (-not [string]::IsNullOrWhiteSpace($PSScriptRoot)) {
    $PSScriptRoot
} elseif (-not [string]::IsNullOrWhiteSpace($MyInvocation.MyCommand.Path)) {
    [System.IO.Path]::GetDirectoryName($MyInvocation.MyCommand.Path)
} else {
    (Get-Location).Path
}
$_evalRepoRoot = [System.IO.Path]::GetDirectoryName($_evalScriptDir.TrimEnd('\', '/'))
$_defaultTasksPath = Join-Path $_evalRepoRoot 'evals\golden-tasks'

function ConvertTo-EvalGlobRegex {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$Glob)

    $normalized = $Glob.Replace('\', '/').Trim()
    while ($normalized.StartsWith('./')) {
        $normalized = $normalized.Substring(2)
    }
    $normalized = $normalized.TrimStart('/')

    if ($normalized -eq '**' -or $normalized -eq '**/*') {
        return '^.*$'
    }

    $sb = [System.Text.StringBuilder]::new()
    [void]$sb.Append('^')
    $i = 0
    $len = $normalized.Length

    while ($i -lt $len) {
        if ($i + 2 -lt $len -and $normalized.Substring($i, 3) -eq '**/') {
            [void]$sb.Append('(?:.*/)?')
            $i += 3
            continue
        }
        if ($i + 2 -lt $len -and $normalized.Substring($i, 3) -eq '/**') {
            if ($i + 3 -eq $len) {
                [void]$sb.Append('(?:/.*)?')
                $i += 3
                continue
            }
        }
        if ($i + 1 -lt $len -and $normalized.Substring($i, 2) -eq '**') {
            [void]$sb.Append('.*')
            $i += 2
            continue
        }

        $ch = $normalized[$i]
        if ($ch -eq '*') {
            [void]$sb.Append('[^/]*')
            $i++
        } elseif ($ch -eq '?') {
            [void]$sb.Append('[^/]')
            $i++
        } elseif ($ch -eq '{') {
            $close = $normalized.IndexOf('}', $i + 1)
            if ($close -gt $i) {
                $inner = $normalized.Substring($i + 1, $close - $i - 1)
                $alts = @($inner.Split(',') | ForEach-Object { [regex]::Escape($_.Trim()) })
                [void]$sb.Append('(?:')
                [void]$sb.Append(($alts -join '|'))
                [void]$sb.Append(')')
                $i = $close + 1
            } else {
                [void]$sb.Append([regex]::Escape($ch.ToString()))
                $i++
            }
        } else {
            [void]$sb.Append([regex]::Escape($ch.ToString()))
            $i++
        }
    }

    [void]$sb.Append('$')
    return $sb.ToString()
}

function Test-EvalGlobMatch {
    param(
        [Parameter(Mandatory)][string]$RelativePath,
        [Parameter(Mandatory)][string]$Glob
    )
    $rel = $RelativePath.Replace('\', '/').TrimStart('/')
    $pattern = ConvertTo-EvalGlobRegex -Glob $Glob
    return [regex]::IsMatch($rel, $pattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
}

function Get-EvalSubmissionFiles {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string]$RootPath)

    $root = [System.IO.Path]::GetFullPath($RootPath).TrimEnd('\', '/')
    if (-not (Test-Path -LiteralPath $root -PathType Container)) {
        throw "SubmissionPath does not exist or is not a directory: '$RootPath'."
    }

    $skipDirs = @('.git', 'node_modules', 'bin', 'obj', '.vs')
    $files = [System.Collections.Generic.List[object]]::new()
    $stack = [System.Collections.Generic.Stack[string]]::new()
    $stack.Push($root)

    while ($stack.Count -gt 0) {
        $dir = $stack.Pop()
        foreach ($sub in (Get-ChildItem -LiteralPath $dir -Directory -ErrorAction SilentlyContinue)) {
            if ($skipDirs -contains $sub.Name) { continue }
            $stack.Push($sub.FullName)
        }
        foreach ($f in (Get-ChildItem -LiteralPath $dir -File -ErrorAction SilentlyContinue)) {
            $rel = $f.FullName.Substring($root.Length).TrimStart('\', '/').Replace('\', '/')
            $files.Add([pscustomobject]@{
                FullName     = $f.FullName
                RelativePath = $rel
                Name         = $f.Name
                BaseName     = $f.BaseName
                Extension    = $f.Extension
            })
        }
    }

    return @($files | Sort-Object RelativePath)
}

function Select-EvalFiles {
    param(
        [object[]]$Files = @(),
        [string]$Glob = '**/*',
        [string[]]$ExcludeGlobs = @()
    )

    $effectiveGlob = if ([string]::IsNullOrWhiteSpace($Glob)) { '**/*' } else { $Glob }
    $matched = [System.Collections.Generic.List[object]]::new()

    foreach ($f in $Files) {
        if (-not (Test-EvalGlobMatch -RelativePath $f.RelativePath -Glob $effectiveGlob)) {
            continue
        }
        $excluded = $false
        foreach ($ex in $ExcludeGlobs) {
            if (-not [string]::IsNullOrWhiteSpace($ex) -and (Test-EvalGlobMatch -RelativePath $f.RelativePath -Glob $ex)) {
                $excluded = $true
                break
            }
        }
        if (-not $excluded) {
            $matched.Add($f)
        }
    }
    return @($matched)
}

function Get-XppSourceFromFile {
    param([Parameter(Mandatory)][string]$FullPath)

    $raw = [System.IO.File]::ReadAllText($FullPath)
    if ($FullPath.EndsWith('.xml', [System.StringComparison]::OrdinalIgnoreCase)) {
        try {
            [xml]$doc = $raw
            $nodes = $doc.SelectNodes('//*[local-name()="Declaration" or local-name()="Source"]')
            if ($null -ne $nodes -and $nodes.Count -gt 0) {
                $parts = [System.Collections.Generic.List[string]]::new()
                foreach ($n in $nodes) {
                    $parts.Add([string]$n.InnerText)
                }
                return ($parts -join "`n")
            }
        } catch {
            return $raw
        }
    }
    return $raw
}

function Get-BalancedCallArguments {
    param(
        [Parameter(Mandatory)][string]$Source,
        [Parameter(Mandatory)][string]$MethodName
    )

    $results = [System.Collections.Generic.List[string]]::new()
    $callRegex = [regex]::new("\.\s*$([regex]::Escape($MethodName))\s*\(", [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)
    $matches = $callRegex.Matches($Source)

    foreach ($m in $matches) {
        $startIdx = $m.Index + $m.Length
        $depth = 1
        $inSingle = $false
        $inDouble = $false
        $i = $startIdx
        $len = $Source.Length

        while ($i -lt $len -and $depth -gt 0) {
            $c = $Source[$i]
            if ($inSingle) {
                if ($c -eq '\' -and ($i + 1) -lt $len) {
                    $i += 2
                    continue
                }
                if ($c -eq "'") {
                    if (($i + 1) -lt $len -and $Source[$i + 1] -eq "'") {
                        $i += 2
                        continue
                    }
                    $inSingle = $false
                }
            } elseif ($inDouble) {
                if ($c -eq '\' -and ($i + 1) -lt $len) {
                    $i += 2
                    continue
                }
                if ($c -eq '"') {
                    $inDouble = $false
                }
            } else {
                if ($c -eq "'") {
                    $inSingle = $true
                } elseif ($c -eq '"') {
                    $inDouble = $true
                } elseif ($c -eq '(') {
                    $depth++
                } elseif ($c -eq ')') {
                    $depth--
                    if ($depth -eq 0) {
                        $results.Add($Source.Substring($startIdx, $i - $startIdx))
                        break
                    }
                }
            }
            $i++
        }
    }

    return @($results)
}

function Split-TopLevelArguments {
    param([Parameter(Mandatory)][string]$ArgText)

    $parts = [System.Collections.Generic.List[string]]::new()
    $depth = 0
    $inSingle = $false
    $inDouble = $false
    $start = 0
    $len = $ArgText.Length
    $i = 0

    while ($i -lt $len) {
        $c = $ArgText[$i]
        if ($inSingle) {
            if ($c -eq '\' -and ($i + 1) -lt $len) { $i += 2; continue }
            if ($c -eq "'") {
                if (($i + 1) -lt $len -and $ArgText[$i + 1] -eq "'") { $i += 2; continue }
                $inSingle = $false
            }
        } elseif ($inDouble) {
            if ($c -eq '\' -and ($i + 1) -lt $len) { $i += 2; continue }
            if ($c -eq '"') { $inDouble = $false }
        } else {
            if ($c -eq "'") { $inSingle = $true }
            elseif ($c -eq '"') { $inDouble = $true }
            elseif ($c -eq '(') { $depth++ }
            elseif ($c -eq ')') { $depth-- }
            elseif ($c -eq ',' -and $depth -eq 0) {
                $parts.Add($ArgText.Substring($start, $i - $start).Trim())
                $start = $i + 1
            }
        }
        $i++
    }
    $parts.Add($ArgText.Substring($start).Trim())
    return @($parts)
}

function Get-XppStringLiteralValue {
    param([Parameter(Mandatory)][string]$Expr)

    $sb = [System.Text.StringBuilder]::new()
    $found = $false
    $i = 0
    $len = $Expr.Length

    while ($i -lt $len) {
        $c = $Expr[$i]
        if ($c -eq "'" -or $c -eq '"') {
            $quote = $c
            $found = $true
            $i++
            while ($i -lt $len) {
                $ch = $Expr[$i]
                if ($ch -eq '\' -and ($i + 1) -lt $len) {
                    $next = $Expr[$i + 1]
                    switch ($next) {
                        'n' { [void]$sb.Append("`n") }
                        'r' { [void]$sb.Append("`r") }
                        't' { [void]$sb.Append("`t") }
                        default { [void]$sb.Append($next) }
                    }
                    $i += 2
                    continue
                }
                if ($ch -eq $quote) {
                    if ($quote -eq "'" -and ($i + 1) -lt $len -and $Expr[$i + 1] -eq "'") {
                        [void]$sb.Append("'")
                        $i += 2
                        continue
                    }
                    $i++
                    break
                }
                [void]$sb.Append($ch)
                $i++
            }
            continue
        }
        $i++
    }

    return [pscustomobject]@{
        HasLiteral = $found
        Value      = $sb.ToString()
    }
}

function Get-EvalCheckProperty {
    param(
        [Parameter(Mandatory)][object]$Check,
        [Parameter(Mandatory)][string]$Name,
        $Default = $null
    )
    if ($null -ne $Check.PSObject.Properties[$Name]) {
        return $Check.$Name
    }
    return $Default
}

function Get-AgentEvalTasks {
    [CmdletBinding()]
    param(
        [string]$TasksPath = '',
        [string]$TaskId = ''
    )

    $resolvedPath = if ([string]::IsNullOrWhiteSpace($TasksPath)) {
        $_defaultTasksPath
    } else {
        $TasksPath
    }

    if (-not (Test-Path -LiteralPath $resolvedPath)) {
        throw "Golden tasks path does not exist: '$resolvedPath'."
    }

    $rawTasks = [System.Collections.Generic.List[object]]::new()

    if (Test-Path -LiteralPath $resolvedPath -PathType Leaf) {
        $parsed = [System.IO.File]::ReadAllText($resolvedPath) | ConvertFrom-Json
        if ($null -ne $parsed.PSObject.Properties['tasks']) {
            foreach ($t in @($parsed.tasks)) {
                $t | Add-Member -NotePropertyName 'sourceFile' -NotePropertyValue $resolvedPath -Force
                $rawTasks.Add($t)
            }
        } elseif ($parsed -is [System.Array]) {
            foreach ($t in $parsed) {
                $t | Add-Member -NotePropertyName 'sourceFile' -NotePropertyValue $resolvedPath -Force
                $rawTasks.Add($t)
            }
        } else {
            $parsed | Add-Member -NotePropertyName 'sourceFile' -NotePropertyValue $resolvedPath -Force
            $rawTasks.Add($parsed)
        }
    } else {
        $taskFiles = @(Get-ChildItem -LiteralPath $resolvedPath -Filter '*.task.json' -File | Sort-Object Name)
        if ($taskFiles.Count -eq 0) {
            $catalogFile = Join-Path $resolvedPath 'tasks.json'
            if (Test-Path -LiteralPath $catalogFile -PathType Leaf) {
                return @(Get-AgentEvalTasks -TasksPath $catalogFile -TaskId $TaskId)
            }
            throw "No *.task.json or tasks.json files found under '$resolvedPath'."
        }
        foreach ($tf in $taskFiles) {
            $t = [System.IO.File]::ReadAllText($tf.FullName) | ConvertFrom-Json
            $t | Add-Member -NotePropertyName 'sourceFile' -NotePropertyValue $tf.FullName -Force
            $rawTasks.Add($t)
        }
    }

    $validated = [System.Collections.Generic.List[object]]::new()
    foreach ($t in $rawTasks) {
        foreach ($reqField in @('id', 'title', 'platform', 'checks')) {
            if ($null -eq $t.PSObject.Properties[$reqField] -or $null -eq $t.$reqField) {
                throw "Golden task in '$($t.sourceFile)' is missing required field '$reqField'."
            }
        }
        $checksArr = @($t.checks)
        if ($checksArr.Count -eq 0) {
            throw "Golden task '$($t.id)' must define at least one check."
        }
        $maxScore = 0
        foreach ($c in $checksArr) {
            foreach ($reqCheckField in @('id', 'type', 'weight', 'description')) {
                if ($null -eq $c.PSObject.Properties[$reqCheckField] -or $null -eq $c.$reqCheckField) {
                    throw "Check in task '$($t.id)' is missing required field '$reqCheckField'."
                }
            }
            $maxScore += [int]$c.weight
        }
        $t | Add-Member -NotePropertyName 'maxScore' -NotePropertyValue $maxScore -Force
        $validated.Add($t)
    }

    if (-not [string]::IsNullOrWhiteSpace($TaskId)) {
        $needle = $TaskId.Trim()
        $found = @($validated | Where-Object {
            $_.id -ieq $needle -or
            ($null -ne $_.PSObject.Properties['slug'] -and $_.slug -ieq $needle) -or
            ($null -ne $_.PSObject.Properties['slug'] -and "$($_.id)-$($_.slug)" -ieq $needle)
        })
        if ($found.Count -eq 0) {
            $avail = ($validated | ForEach-Object { $_.id }) -join ', '
            throw "Golden task '$TaskId' not found. Available tasks: $avail."
        }
        return @($found)
    }

    return @($validated | Sort-Object id)
}

function Test-EvalRequiredFile {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/*')
    $exclude = @(Get-EvalCheckProperty -Check $Check -Name 'excludeGlobs' -Default @())
    $minCount = [int](Get-EvalCheckProperty -Check $Check -Name 'minCount' -Default 1)

    $matched = @(Select-EvalFiles -Files $Files -Glob $glob -ExcludeGlobs $exclude)
    if ($matched.Count -ge $minCount) {
        $sample = ($matched | Select-Object -First 3 | ForEach-Object { $_.RelativePath }) -join ', '
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Matched $($matched.Count) file(s): $sample"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "Matched $($matched.Count) file(s) for '$glob' (required >= $minCount)"
        Failures = @("Missing required file matching '$glob' (found $($matched.Count), expected >= $minCount).")
    }
}

function Test-EvalForbiddenFile {
    param([object]$Check, [object[]]$Files)
    $globs = @(Get-EvalCheckProperty -Check $Check -Name 'globs' -Default @())
    $singleGlob = Get-EvalCheckProperty -Check $Check -Name 'glob' -Default ''
    if ($globs.Count -eq 0 -and -not [string]::IsNullOrWhiteSpace([string]$singleGlob)) {
        $globs = @([string]$singleGlob)
    }
    $exclude = @(Get-EvalCheckProperty -Check $Check -Name 'excludeGlobs' -Default @())

    $hits = [System.Collections.Generic.List[string]]::new()
    $seen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
    foreach ($g in $globs) {
        foreach ($f in (Select-EvalFiles -Files $Files -Glob ([string]$g) -ExcludeGlobs $exclude)) {
            if ($seen.Add($f.RelativePath)) {
                $hits.Add($f.RelativePath)
            }
        }
    }

    if ($hits.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Zero forbidden files across $($globs.Count) rule(s)"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "Found $($hits.Count) forbidden file(s)"
        Failures = @($hits | ForEach-Object { "Forbidden file present: $_" })
    }
}

function Test-EvalRequiredPattern {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/*')
    $exclude = @(Get-EvalCheckProperty -Check $Check -Name 'excludeGlobs' -Default @())
    $pattern = [string](Get-EvalCheckProperty -Check $Check -Name 'pattern' -Default '')
    $minMatches = [int](Get-EvalCheckProperty -Check $Check -Name 'minMatches' -Default 1)
    $caseSensitive = [bool](Get-EvalCheckProperty -Check $Check -Name 'caseSensitive' -Default $false)

    $rxOpts = if ($caseSensitive) {
        [System.Text.RegularExpressions.RegexOptions]::None
    } else {
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    }

    $candidates = @(Select-EvalFiles -Files $Files -Glob $glob -ExcludeGlobs $exclude)
    $matchedFiles = [System.Collections.Generic.List[string]]::new()
    foreach ($f in $candidates) {
        $content = [System.IO.File]::ReadAllText($f.FullName)
        if ([regex]::IsMatch($content, $pattern, $rxOpts)) {
            $matchedFiles.Add($f.RelativePath)
        }
    }

    if ($matchedFiles.Count -ge $minMatches) {
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Pattern matched in $($matchedFiles.Count) file(s): $(($matchedFiles | Select-Object -First 3) -join ', ')"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "Pattern matched in $($matchedFiles.Count)/$($candidates.Count) file(s) for '$glob'"
        Failures = @("Required pattern '$pattern' matched $($matchedFiles.Count) file(s) in '$glob' (expected >= $minMatches).")
    }
}

function Test-EvalForbiddenPattern {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/*')
    $exclude = @(Get-EvalCheckProperty -Check $Check -Name 'excludeGlobs' -Default @())
    $pattern = [string](Get-EvalCheckProperty -Check $Check -Name 'pattern' -Default '')
    $caseSensitive = [bool](Get-EvalCheckProperty -Check $Check -Name 'caseSensitive' -Default $false)

    $rxOpts = if ($caseSensitive) {
        [System.Text.RegularExpressions.RegexOptions]::None
    } else {
        [System.Text.RegularExpressions.RegexOptions]::IgnoreCase
    }

    $candidates = @(Select-EvalFiles -Files $Files -Glob $glob -ExcludeGlobs $exclude)
    $failures = [System.Collections.Generic.List[string]]::new()
    foreach ($f in $candidates) {
        $content = [System.IO.File]::ReadAllText($f.FullName)
        if ([regex]::IsMatch($content, $pattern, $rxOpts)) {
            $failures.Add("Forbidden pattern '$pattern' found in $($f.RelativePath)")
        }
    }

    if ($failures.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Scanned $($candidates.Count) file(s); zero matches"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "Found forbidden pattern in $($failures.Count) file(s)"
        Failures = @($failures)
    }
}

function Test-EvalXppCocExtension {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/AxClass/*.xml')
    $targetPattern = [string](Get-EvalCheckProperty -Check $Check -Name 'targetPattern' -Default '')
    $requiredNextMethod = [string](Get-EvalCheckProperty -Check $Check -Name 'requiredNextMethod' -Default '')

    $candidates = @(Select-EvalFiles -Files $Files -Glob $glob)
    $failures = [System.Collections.Generic.List[string]]::new()
    $cocFiles = [System.Collections.Generic.List[object]]::new()

    foreach ($f in $candidates) {
        $src = Get-XppSourceFromFile -FullPath $f.FullName
        if ($src -match '\[\s*ExtensionOf\s*\(([^\[\]]+)\)\s*\]') {
            $extTarget = $Matches[1].Trim()
            $cocFiles.Add([pscustomobject]@{
                File      = $f
                Source    = $src
                ExtTarget = $extTarget
            })
        }
    }

    if ($cocFiles.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $false
            Evidence = "Scanned $($candidates.Count) AxClass file(s); zero [ExtensionOf(...)] classes found"
            Failures = @("No X++ [ExtensionOf(...)] Chain of Command class found under '$glob'.")
        }
    }

    $targetMatched = [string]::IsNullOrWhiteSpace($targetPattern)
    $nextMatched = [string]::IsNullOrWhiteSpace($requiredNextMethod)

    foreach ($item in $cocFiles) {
        $f = $item.File
        $src = $item.Source

        if (-not [string]::IsNullOrWhiteSpace($targetPattern) -and
            [regex]::IsMatch($item.ExtTarget, $targetPattern, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
            $targetMatched = $true
        }

        $declMatch = [regex]::Match(
            $src,
            '(?im)\b(?:(?:public|internal)\s+)?(final\s+)?class\s+([A-Za-z_][A-Za-z0-9_]*)'
        )
        if (-not $declMatch.Success) {
            $failures.Add("$($f.RelativePath): unable to find X++ class declaration.")
            continue
        }

        $hasFinal = -not [string]::IsNullOrWhiteSpace($declMatch.Groups[1].Value)
        $className = $declMatch.Groups[2].Value

        if (-not $hasFinal) {
            $failures.Add("$($f.RelativePath): CoC class '$className' must be declared 'final'.")
        }
        if (-not $className.EndsWith('_Extension', [System.StringComparison]::Ordinal)) {
            $failures.Add("$($f.RelativePath): CoC class '$className' must end with '_Extension'.")
        }
        if (-not $f.BaseName.EndsWith('_Extension', [System.StringComparison]::Ordinal)) {
            $failures.Add("$($f.RelativePath): CoC filename '$($f.Name)' must end with '_Extension.xml'.")
        }
        if ($f.BaseName -cne $className) {
            $failures.Add("$($f.RelativePath): filename base '$($f.BaseName)' does not match class name '$className'.")
        }

        if (-not [string]::IsNullOrWhiteSpace($requiredNextMethod)) {
            $nextRx = "\bnext\s+$([regex]::Escape($requiredNextMethod))\s*\("
            if ([regex]::IsMatch($src, $nextRx, [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)) {
                $nextMatched = $true
            }
        }
    }

    if (-not $targetMatched) {
        $failures.Add("No CoC class targets expected extension point '$targetPattern'.")
    }
    if (-not $nextMatched) {
        $failures.Add("No CoC class invokes 'next $requiredNextMethod(...)'.")
    }

    if ($failures.Count -eq 0) {
        $names = ($cocFiles | ForEach-Object { $_.File.BaseName }) -join ', '
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Verified $($cocFiles.Count) CoC class(es): $names"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "$($failures.Count) CoC violation(s) across $($cocFiles.Count) class(es)"
        Failures = @($failures)
    }
}

function Test-EvalXppLabels {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/{AxEnum,AxTableExtension,AxClass}/*.xml')
    $exclude = @(Get-EvalCheckProperty -Check $Check -Name 'excludeGlobs' -Default @())

    $candidates = @(Select-EvalFiles -Files $Files -Glob $glob -ExcludeGlobs $exclude)
    $failures = [System.Collections.Generic.List[string]]::new()
    $labelCount = 0
    $labelRx = [regex]::new('@[A-Za-z][A-Za-z0-9_]*:[A-Za-z0-9_]+')
    $uiCallRx = [regex]::new('(?i)\b(?:checkFailed|error|warning|info)\s*\(\s*(?:strFmt\s*\(\s*)?([''"])([^''"\r\n]+)\1')

    foreach ($f in $candidates) {
        $raw = [System.IO.File]::ReadAllText($f.FullName)
        $labelCount += $labelRx.Matches($raw).Count

        $src = Get-XppSourceFromFile -FullPath $f.FullName
        foreach ($m in $uiCallRx.Matches($src)) {
            $literal = $m.Groups[2].Value.Trim()
            if (-not $labelRx.IsMatch($literal)) {
                $failures.Add("$($f.RelativePath): hardcoded UI string '$literal' must use @LabelFile:LabelId.")
            }
        }
    }

    if ($labelCount -eq 0) {
        $failures.Add("No @LabelFile:LabelId label references found across $($candidates.Count) file(s).")
    }

    if ($failures.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Found $labelCount @LabelFile:LabelId reference(s) and zero hardcoded UI strings"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "Labels=$labelCount, Violations=$($failures.Count)"
        Failures = @($failures)
    }
}

function Test-EvalPpSecurityRoleLeastPrivilege {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/Roles/*.xml')
    $requiredLevels = @(Get-EvalCheckProperty -Check $Check -Name 'requiredLevels' -Default @('Local'))
    $forbiddenActions = @(Get-EvalCheckProperty -Check $Check -Name 'forbiddenActions' -Default @('Create', 'Write', 'Delete', 'Assign', 'Share'))
    $forbiddenLevels = @(Get-EvalCheckProperty -Check $Check -Name 'forbiddenLevels' -Default @('Global'))

    $roleFiles = @(Select-EvalFiles -Files $Files -Glob $glob)
    if ($roleFiles.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $false
            Evidence = "Zero Role XML files found for '$glob'"
            Failures = @("No Dataverse Security Role XML found matching '$glob'.")
        }
    }

    $failures = [System.Collections.Generic.List[string]]::new()
    $customPrivCount = 0
    $requiredLevelCount = 0
    $privRx = [regex]::new('^prv(Create|Read|Write|Delete|Append|AppendTo|Assign|Share)([a-z]{2,8}_[a-z0-9_]+)$', [System.Text.RegularExpressions.RegexOptions]::IgnoreCase)

    foreach ($rf in $roleFiles) {
        try {
            [xml]$doc = [System.IO.File]::ReadAllText($rf.FullName)
        } catch {
            $failures.Add("$($rf.RelativePath): invalid XML ($($_.Exception.Message)).")
            continue
        }

        $privNodes = $doc.SelectNodes('//*[local-name()="RolePrivilege"]')
        if ($null -eq $privNodes -or $privNodes.Count -eq 0) {
            $failures.Add("$($rf.RelativePath): contains zero <RolePrivilege> entries.")
            continue
        }

        foreach ($node in $privNodes) {
            $pName = [string]$node.GetAttribute('name')
            $pLevel = [string]$node.GetAttribute('level')
            $pm = $privRx.Match($pName)
            if (-not $pm.Success) { continue }

            $customPrivCount++
            $action = $pm.Groups[1].Value
            $table = $pm.Groups[2].Value

            if ($requiredLevels -contains $pLevel) {
                $requiredLevelCount++
            }
            if (($forbiddenActions -contains $action) -and ($forbiddenLevels -contains $pLevel)) {
                $failures.Add("$($rf.RelativePath): overly broad privilege '$pName' (action=$action on '$table') has level='$pLevel'.")
            }
        }
    }

    if ($customPrivCount -eq 0) {
        $failures.Add("No custom-table RolePrivilege entries (e.g. prvReadmyf_*) found in Roles XML.")
    } elseif ($requiredLevelCount -eq 0) {
        $failures.Add("No custom-table privileges use required least-privilege level(s): $($requiredLevels -join ', ').")
    }

    if ($failures.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Checked $($roleFiles.Count) role file(s), $customPrivCount custom privilege(s), $requiredLevelCount at $($requiredLevels -join '/')"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "$($failures.Count) least-privilege violation(s) across $($roleFiles.Count) role file(s)"
        Failures = @($failures)
    }
}

function Test-EvalPpHygiene {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/*')
    $exclude = @(Get-EvalCheckProperty -Check $Check -Name 'excludeGlobs' -Default @())
    $allowNonZeroGuids = [bool](Get-EvalCheckProperty -Check $Check -Name 'allowNonZeroGuids' -Default $false)

    $binaryExts = @('.png', '.jpg', '.jpeg', '.gif', '.ico', '.pdf', '.zip', '.dll', '.exe', '.woff', '.woff2')
    $candidates = @(Select-EvalFiles -Files $Files -Glob $glob -ExcludeGlobs $exclude)
    $failures = [System.Collections.Generic.List[string]]::new()

    $urlRx = [regex]::new('(?i)https?://[^\s"''<>]*\.(?:dynamics\.com|sharepoint\.com|powerplatform\.com)')
    $secretRx = [regex]::new('(?i)(?:client_secret|clientSecret|apiKey|api_key|SharedAccessSignature|AccountKey)\s*[:=]\s*[''"]?([A-Za-z0-9+/=._\-]{8,})')
    $guidRx = [regex]::new('\b([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})\b')
    $zeroGuid = '00000000-0000-0000-0000-000000000000'

    foreach ($f in $candidates) {
        if ($binaryExts -contains $f.Extension.ToLowerInvariant()) { continue }
        $content = [System.IO.File]::ReadAllText($f.FullName)

        foreach ($m in $urlRx.Matches($content)) {
            $failures.Add("$($f.RelativePath): hardcoded environment URL '$($m.Value)'.")
        }
        foreach ($m in $secretRx.Matches($content)) {
            $val = $m.Groups[1].Value
            if ($val -match '^(?:placeholder|example|dummy|changeme|process\.env)$') { continue }
            $failures.Add("$($f.RelativePath): possible hardcoded secret near '$($m.Value.Substring(0, [Math]::Min(32, $m.Value.Length)))'.")
        }
        if (-not $allowNonZeroGuids) {
            foreach ($m in $guidRx.Matches($content)) {
                $g = $m.Groups[1].Value.ToLowerInvariant()
                if ($g -ne $zeroGuid) {
                    $failures.Add("$($f.RelativePath): non-zero GUID '$g' found.")
                }
            }
        }
    }

    if ($failures.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Scanned $($candidates.Count) file(s); zero URL, secret, or GUID leaks"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "Found $($failures.Count) hygiene violation(s)"
        Failures = @($failures)
    }
}

function Test-EvalXppAiDescriptionBudget {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/AxClass/*.xml')
    $maxEntityChars = [int](Get-EvalCheckProperty -Check $Check -Name 'maxEntityChars' -Default 1500)
    $maxFieldChars = [int](Get-EvalCheckProperty -Check $Check -Name 'maxFieldChars' -Default 500)
    $minFieldDescriptions = [int](Get-EvalCheckProperty -Check $Check -Name 'minFieldDescriptions' -Default 1)

    $candidates = @(Select-EvalFiles -Files $Files -Glob $glob)
    $failures = [System.Collections.Generic.List[string]]::new()
    $providerFiles = [System.Collections.Generic.List[object]]::new()

    foreach ($f in $candidates) {
        $src = Get-XppSourceFromFile -FullPath $f.FullName
        if ($src -match '\[\s*McpAiDescriptionProviderAttribute\s*\]') {
            $providerFiles.Add([pscustomobject]@{ File = $f; Source = $src })
        }
    }

    if ($providerFiles.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $false
            Evidence = "Scanned $($candidates.Count) file(s); zero [McpAiDescriptionProviderAttribute] providers found"
            Failures = @("No class containing [McpAiDescriptionProviderAttribute] found under '$glob'.")
        }
    }

    $totalEntityChars = 0
    $fieldCharMap = @{}
    $validSigRx = [regex]::new('(?is)\[\s*McpAiDescriptionProviderAttribute\s*\]\s*public\s+static\s+void\s+[A-Za-z_][A-Za-z0-9_]*\s*\(\s*McpIAiDescriptionBuilder\s+[A-Za-z_][A-Za-z0-9_]*\s*\)')
    $fieldStrRx = [regex]::new('(?i)^fieldStr\s*\(\s*([A-Za-z_][A-Za-z0-9_]*)\s*,\s*([A-Za-z_][A-Za-z0-9_]*)\s*\)$')

    foreach ($pf in $providerFiles) {
        $src = $pf.Source
        $rel = $pf.File.RelativePath

        if (-not $validSigRx.IsMatch($src)) {
            if ($src -match '\bMcpAiDescriptionBuilder\b') {
                $failures.Add("${rel}: provider method uses concrete 'McpAiDescriptionBuilder'; must use interface 'McpIAiDescriptionBuilder'.")
            } else {
                $failures.Add("${rel}: [McpAiDescriptionProviderAttribute] method must be 'public static void <Name>(McpIAiDescriptionBuilder <param>)'.")
            }
        }

        foreach ($argText in (Get-BalancedCallArguments -Source $src -MethodName 'appendDescription')) {
            $lit = Get-XppStringLiteralValue -Expr $argText
            if ($lit.HasLiteral) {
                $totalEntityChars += $lit.Value.Length
            }
        }

        foreach ($argText in (Get-BalancedCallArguments -Source $src -MethodName 'appendFieldDescription')) {
            $parts = @(Split-TopLevelArguments -ArgText $argText)
            if ($parts.Count -lt 2) {
                $failures.Add("${rel}: appendFieldDescription() requires two arguments (fieldStr(...), description).")
                continue
            }
            $fm = $fieldStrRx.Match($parts[0])
            if (-not $fm.Success) {
                $failures.Add("${rel}: appendFieldDescription() first argument '$($parts[0])' must use compile-time validated fieldStr(Entity, Field).")
                continue
            }
            $fieldKey = "$($fm.Groups[1].Value).$($fm.Groups[2].Value)"
            $lit = Get-XppStringLiteralValue -Expr $parts[1]
            if (-not $lit.HasLiteral -or $lit.Value.Length -eq 0) {
                $failures.Add("${rel}: appendFieldDescription() for '$fieldKey' has empty description.")
                continue
            }
            if (-not $fieldCharMap.ContainsKey($fieldKey)) {
                $fieldCharMap[$fieldKey] = 0
            }
            $fieldCharMap[$fieldKey] += $lit.Value.Length
        }
    }

    if ($totalEntityChars -eq 0) {
        $failures.Add("Entity description is missing or empty (no appendDescription() string literal found).")
    } elseif ($totalEntityChars -gt $maxEntityChars) {
        $failures.Add("Combined entity description length $totalEntityChars exceeds budget of $maxEntityChars characters.")
    }

    if ($fieldCharMap.Count -lt $minFieldDescriptions) {
        $failures.Add("Found $($fieldCharMap.Count) field description(s); required at least $minFieldDescriptions.")
    }

    $maxObservedField = 0
    foreach ($k in $fieldCharMap.Keys) {
        $len = [int]$fieldCharMap[$k]
        if ($len -gt $maxObservedField) { $maxObservedField = $len }
        if ($len -gt $maxFieldChars) {
            $failures.Add("Field description for '$k' has length $len which exceeds budget of $maxFieldChars characters.")
        }
    }

    $evidence = "Entity=$totalEntityChars/$maxEntityChars chars; Fields=$($fieldCharMap.Count) (max $maxObservedField/$maxFieldChars chars)"
    if ($failures.Count -eq 0) {
        return [pscustomobject]@{ Passed = $true; Evidence = $evidence; Failures = @() }
    }
    return [pscustomobject]@{ Passed = $false; Evidence = $evidence; Failures = @($failures) }
}

function Test-EvalAxSkillFrontmatter {
    param([object]$Check, [object[]]$Files)
    $glob = [string](Get-EvalCheckProperty -Check $Check -Name 'glob' -Default '**/AxSkills/*/SKILL.md')
    $namePattern = [string](Get-EvalCheckProperty -Check $Check -Name 'namePattern' -Default '^[a-z]{2,8}-[a-z0-9]+(?:-[a-z0-9]+)*$')

    $skillFiles = @(Select-EvalFiles -Files $Files -Glob $glob)
    if ($skillFiles.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $false
            Evidence = "Zero AxSkills SKILL.md files matched '$glob'"
            Failures = @("No built-in AxSkills SKILL.md file found matching '$glob'.")
        }
    }

    $failures = [System.Collections.Generic.List[string]]::new()
    $verifiedNames = [System.Collections.Generic.List[string]]::new()
    $mcpToolRx = [regex]::new('\b(?:data_get_entity_metadata|data_find_entities|data_create_entity_record|data_update_entity_record|form_open_menu_item|form_get_form_state|iq_read_skill)\b')

    foreach ($sf in $skillFiles) {
        $raw = [System.IO.File]::ReadAllText($sf.FullName)
        if ($raw.Length -gt 0 -and [int]$raw[0] -eq 0xFEFF) {
            $raw = $raw.Substring(1)
        }
        $lines = @($raw -split "`r?`n")
        if ($lines.Count -lt 3 -or $lines[0].Trim() -ne '---') {
            $failures.Add("$($sf.RelativePath): missing opening YAML frontmatter delimiter '---'.")
            continue
        }

        $closeIdx = -1
        for ($i = 1; $i -lt $lines.Count; $i++) {
            if ($lines[$i].Trim() -eq '---') {
                $closeIdx = $i
                break
            }
        }
        if ($closeIdx -lt 0) {
            $failures.Add("$($sf.RelativePath): missing closing YAML frontmatter delimiter '---'.")
            continue
        }

        $fmLines = @($lines[1..($closeIdx - 1)])
        $fm = @{}
        $idx = 0
        while ($idx -lt $fmLines.Count) {
            $line = $fmLines[$idx]
            if ($line -match '^\s*([A-Za-z_][A-Za-z0-9_-]*)\s*:\s*(.*)$') {
                $k = $Matches[1].Trim().ToLowerInvariant()
                $v = $Matches[2].Trim()
                if ($v -match '^[>|][+-]?$') {
                    $blockParts = [System.Collections.Generic.List[string]]::new()
                    $idx++
                    while ($idx -lt $fmLines.Count -and ($fmLines[$idx] -match '^\s+\S' -or [string]::IsNullOrWhiteSpace($fmLines[$idx]))) {
                        if (-not [string]::IsNullOrWhiteSpace($fmLines[$idx])) {
                            $blockParts.Add($fmLines[$idx].Trim())
                        }
                        $idx++
                    }
                    $fm[$k] = ($blockParts -join ' ').Trim()
                    continue
                } else {
                    if ($v.Length -ge 2 -and (($v.StartsWith('"') -and $v.EndsWith('"')) -or ($v.StartsWith("'") -and $v.EndsWith("'")))) {
                        $v = $v.Substring(1, $v.Length - 2)
                    }
                    $fm[$k] = $v.Trim()
                }
            }
            $idx++
        }

        $skillName = if ($fm.ContainsKey('name')) { [string]$fm['name'] } else { '' }
        $skillDesc = if ($fm.ContainsKey('description')) { [string]$fm['description'] } else { '' }

        if ([string]::IsNullOrWhiteSpace($skillName)) {
            $failures.Add("$($sf.RelativePath): YAML frontmatter is missing 'name'.")
        } elseif (-not [regex]::IsMatch($skillName, $namePattern)) {
            $failures.Add("$($sf.RelativePath): frontmatter name '$skillName' does not match required pattern '$namePattern'.")
        } else {
            $verifiedNames.Add($skillName)
        }

        if ([string]::IsNullOrWhiteSpace($skillDesc) -or $skillDesc.Length -lt 15) {
            $failures.Add("$($sf.RelativePath): YAML frontmatter 'description' is missing or too short (< 15 chars).")
        }

        $body = if ($closeIdx + 1 -lt $lines.Count) {
            ($lines[($closeIdx + 1)..($lines.Count - 1)] -join "`n")
        } else {
            ''
        }
        if ($body -notmatch '(?m)^##\s+\S') {
            $failures.Add("$($sf.RelativePath): Markdown body must include at least one '##' section heading.")
        }
        if ($mcpToolRx.IsMatch($body)) {
            $m = $mcpToolRx.Match($body)
            $failures.Add("$($sf.RelativePath): must not hardcode MCP tool name '$($m.Value)' in SKILL.md.")
        }
    }

    if ($failures.Count -eq 0) {
        return [pscustomobject]@{
            Passed   = $true
            Evidence = "Verified $($skillFiles.Count) AxSkill(s): $($verifiedNames -join ', ')"
            Failures = @()
        }
    }
    return [pscustomobject]@{
        Passed   = $false
        Evidence = "$($failures.Count) AxSkill frontmatter/body violation(s)"
        Failures = @($failures)
    }
}

function Invoke-AgentEvalCheck {
    param(
        [Parameter(Mandatory)][object]$Check,
        [object[]]$Files = @()
    )

    $result = switch ($Check.type) {
        'required_file'                    { Test-EvalRequiredFile -Check $Check -Files $Files }
        'forbidden_file'                   { Test-EvalForbiddenFile -Check $Check -Files $Files }
        'required_pattern'                 { Test-EvalRequiredPattern -Check $Check -Files $Files }
        'forbidden_pattern'                { Test-EvalForbiddenPattern -Check $Check -Files $Files }
        'xpp_coc_extension'                { Test-EvalXppCocExtension -Check $Check -Files $Files }
        'xpp_labels'                       { Test-EvalXppLabels -Check $Check -Files $Files }
        'pp_security_role_least_privilege' { Test-EvalPpSecurityRoleLeastPrivilege -Check $Check -Files $Files }
        'pp_hygiene'                       { Test-EvalPpHygiene -Check $Check -Files $Files }
        'xpp_ai_description_budget'        { Test-EvalXppAiDescriptionBudget -Check $Check -Files $Files }
        'ax_skill_frontmatter'             { Test-EvalAxSkillFrontmatter -Check $Check -Files $Files }
        default {
            throw "Unsupported golden task check type '$($Check.type)' in check '$($Check.id)'."
        }
    }

    $weight = [int]$Check.weight
    $earned = if ($result.Passed) { $weight } else { 0 }

    return [pscustomobject]@{
        id          = [string]$Check.id
        category    = [string](Get-EvalCheckProperty -Check $Check -Name 'category' -Default 'general')
        type        = [string]$Check.type
        passed      = [bool]$result.Passed
        weight      = $weight
        earned      = $earned
        description = [string]$Check.description
        evidence    = [string]$result.Evidence
        failures    = @($result.Failures)
    }
}

function Invoke-AgentEvalTaskGrade {
    [CmdletBinding()]
    param(
        [object]$Task = $null,
        [string]$TaskId = '',
        [string]$TasksPath = '',
        [Parameter(Mandatory)][string]$SubmissionPath,
        [string]$ModelLabel = 'unlabeled',
        [string]$SkillVersion = '',
        [string]$OutReport = ''
    )

    $resolvedTask = $Task
    if ($null -eq $resolvedTask) {
        if ([string]::IsNullOrWhiteSpace($TaskId)) {
            throw 'Either -Task or -TaskId must be specified.'
        }
        $resolvedTask = (Get-AgentEvalTasks -TasksPath $TasksPath -TaskId $TaskId)[0]
    }

    $fullSubPath = [System.IO.Path]::GetFullPath($SubmissionPath)
    $files = @(Get-EvalSubmissionFiles -RootPath $fullSubPath)

    $checkResults = [System.Collections.Generic.List[object]]::new()
    $score = 0
    $maxScore = 0
    $passedCount = 0

    foreach ($c in @($resolvedTask.checks)) {
        $cr = Invoke-AgentEvalCheck -Check $c -Files $files
        $checkResults.Add($cr)
        $score += $cr.earned
        $maxScore += $cr.weight
        if ($cr.passed) { $passedCount++ }
    }

    $pct = if ($maxScore -gt 0) { [math]::Round(($score * 100.0) / $maxScore, 1) } else { 0.0 }
    $report = [pscustomobject]@{
        schemaVersion  = '1.0'
        evaluatedAt    = [DateTime]::UtcNow.ToString('yyyy-MM-ddTHH:mm:ssZ')
        modelLabel     = if ([string]::IsNullOrWhiteSpace($ModelLabel)) { 'unlabeled' } else { $ModelLabel.Trim() }
        skillVersion   = if ($null -eq $SkillVersion) { '' } else { $SkillVersion.Trim() }
        taskId         = [string]$resolvedTask.id
        taskTitle      = [string]$resolvedTask.title
        platform       = [string]$resolvedTask.platform
        submissionPath = $fullSubPath
        passed         = ($passedCount -eq $checkResults.Count -and $score -eq $maxScore)
        score          = $score
        maxScore       = $maxScore
        scorePercent   = $pct
        passedChecks   = $passedCount
        totalChecks    = $checkResults.Count
        checks         = @($checkResults)
    }

    if (-not [string]::IsNullOrWhiteSpace($OutReport)) {
        $outFull = [System.IO.Path]::GetFullPath($OutReport)
        $outDir = [System.IO.Path]::GetDirectoryName($outFull)
        if (-not [string]::IsNullOrWhiteSpace($outDir) -and -not (Test-Path -LiteralPath $outDir)) {
            New-Item -ItemType Directory -Path $outDir -Force | Out-Null
        }
        $jsonText = $report | ConvertTo-Json -Depth 8
        [System.IO.File]::WriteAllText($outFull, $jsonText, [System.Text.UTF8Encoding]::new($false))
    }

    return $report
}

function Compare-AgentEvalReports {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string[]]$ReportPaths
    )

    $expandedPaths = [System.Collections.Generic.List[string]]::new()
    foreach ($rp in $ReportPaths) {
        if ([string]::IsNullOrWhiteSpace($rp)) { continue }
        foreach ($piece in ($rp -split ',')) {
            $trimmed = $piece.Trim()
            if (-not [string]::IsNullOrWhiteSpace($trimmed)) {
                $expandedPaths.Add($trimmed)
            }
        }
    }

    if ($expandedPaths.Count -lt 2) {
        throw 'Compare-AgentEvalReports requires at least two report JSON file paths.'
    }

    $entries = [System.Collections.Generic.List[object]]::new()
    foreach ($p in $expandedPaths) {
        if (-not (Test-Path -LiteralPath $p -PathType Leaf)) {
            throw "Report file does not exist: '$p'."
        }
        $parsed = [System.IO.File]::ReadAllText($p) | ConvertFrom-Json
        $fileTag = [System.IO.Path]::GetFileNameWithoutExtension($p)
        if ($null -ne $parsed.PSObject.Properties['results']) {
            foreach ($r in @($parsed.results)) {
                $entries.Add([pscustomobject]@{ Report = $r; SourceTag = $fileTag })
            }
        } else {
            $entries.Add([pscustomobject]@{ Report = $parsed; SourceTag = $fileTag })
        }
    }

    $candidates = [System.Collections.Generic.List[string]]::new()
    $taskIds = [System.Collections.Generic.List[string]]::new()
    $grid = @{} # "$candidate|$taskId" -> Report

    foreach ($e in $entries) {
        $r = $e.Report
        $mLabel = if ($null -ne $r.PSObject.Properties['modelLabel'] -and -not [string]::IsNullOrWhiteSpace([string]$r.modelLabel)) {
            [string]$r.modelLabel
        } else {
            $e.SourceTag
        }
        $sVer = if ($null -ne $r.PSObject.Properties['skillVersion']) { [string]$r.skillVersion } else { '' }
        $colKey = if ([string]::IsNullOrWhiteSpace($sVer)) { $mLabel } else { "$mLabel ($sVer)" }
        $tId = [string]$r.taskId

        if ($grid.ContainsKey("$colKey|$tId")) {
            $colKey = "$colKey [$($e.SourceTag)]"
        }

        if (-not ($candidates -contains $colKey)) { $candidates.Add($colKey) }
        if (-not ($taskIds -contains $tId)) { $taskIds.Add($tId) }
        $grid["$colKey|$tId"] = $r
    }

    $sortedTasks = @($taskIds | Sort-Object)
    $taskRows = [System.Collections.Generic.List[object]]::new()
    $checkDeltas = [System.Collections.Generic.List[object]]::new()

    foreach ($tId in $sortedTasks) {
        $rowScores = [ordered]@{}
        $checkIdOrder = [System.Collections.Generic.List[string]]::new()
        $checkStates = @{} # checkId -> hashtable candidate -> passed

        foreach ($cand in $candidates) {
            $rep = $grid["$cand|$tId"]
            if ($null -ne $rep) {
                $status = if ($rep.passed) { 'PASS' } else { 'FAIL' }
                $rowScores[$cand] = [pscustomobject]@{
                    passed       = [bool]$rep.passed
                    status       = $status
                    score        = [int]$rep.score
                    maxScore     = [int]$rep.maxScore
                    scorePercent = [double]$rep.scorePercent
                    display      = "$($rep.score)/$($rep.maxScore) ($status)"
                }
                foreach ($c in @($rep.checks)) {
                    if (-not ($checkIdOrder -contains $c.id)) { $checkIdOrder.Add([string]$c.id) }
                    if (-not $checkStates.ContainsKey($c.id)) { $checkStates[$c.id] = [ordered]@{} }
                    $checkStates[$c.id][$cand] = [bool]$c.passed
                }
            } else {
                $rowScores[$cand] = $null
            }
        }

        $taskRows.Add([pscustomobject]@{
            taskId = $tId
            scores = $rowScores
        })

        foreach ($cid in $checkIdOrder) {
            $vals = @($checkStates[$cid].Values)
            $distinct = @($vals | Select-Object -Unique)
            if ($distinct.Count -gt 1 -or ($distinct.Count -eq 1 -and -not $distinct[0])) {
                $checkDeltas.Add([pscustomobject]@{
                    taskId   = $tId
                    checkId  = $cid
                    outcomes = $checkStates[$cid]
                })
            }
        }
    }

    $summary = [System.Collections.Generic.List[object]]::new()
    foreach ($cand in $candidates) {
        $evalCount = 0
        $passCount = 0
        $totScore = 0
        $totMax = 0
        foreach ($tId in $sortedTasks) {
            $rep = $grid["$cand|$tId"]
            if ($null -ne $rep) {
                $evalCount++
                if ($rep.passed) { $passCount++ }
                $totScore += [int]$rep.score
                $totMax += [int]$rep.maxScore
            }
        }
        $avgPct = if ($totMax -gt 0) { [math]::Round(($totScore * 100.0) / $totMax, 1) } else { 0.0 }
        $passRate = if ($evalCount -gt 0) { [math]::Round(($passCount * 100.0) / $evalCount, 1) } else { 0.0 }
        $summary.Add([pscustomobject]@{
            candidate           = $cand
            tasksEvaluated      = $evalCount
            tasksPassed         = $passCount
            passRatePercent     = $passRate
            totalScore          = $totScore
            totalMaxScore       = $totMax
            averageScorePercent = $avgPct
        })
    }

    $ranked = @($summary | Sort-Object -Property @{ Expression = 'averageScorePercent'; Descending = $true }, @{ Expression = 'tasksPassed'; Descending = $true }, 'candidate')
    $leader = if ($ranked.Count -gt 0) { $ranked[0].candidate } else { '' }

    # Build clean side-by-side scoreboard text
    $sb = [System.Text.StringBuilder]::new()
    $taskColWidth = [Math]::Max(8, ($sortedTasks | ForEach-Object { $_.Length } | Measure-Object -Maximum).Maximum)
    $candWidths = @{}
    $overallCells = @{}
    foreach ($cand in $candidates) {
        $s = $summary | Where-Object { $_.candidate -eq $cand } | Select-Object -First 1
        $overallTxt = "$($s.averageScorePercent)% ($($s.tasksPassed)/$($s.tasksEvaluated) pass)"
        $overallCells[$cand] = $overallTxt

        $w = [Math]::Max([Math]::Max($cand.Length, $overallTxt.Length), 16)
        foreach ($row in $taskRows) {
            $cell = $row.scores[$cand]
            if ($null -ne $cell -and $cell.display.Length -gt $w) { $w = $cell.display.Length }
        }
        $candWidths[$cand] = $w
    }

    [void]$sb.AppendLine('Agent Evaluation Comparison Scoreboard')
    $headerParts = @('Task'.PadRight($taskColWidth))
    $sepParts = @('-' * $taskColWidth)
    foreach ($cand in $candidates) {
        $headerParts += $cand.PadRight($candWidths[$cand])
        $sepParts += ('-' * $candWidths[$cand])
    }
    [void]$sb.AppendLine(($headerParts -join ' | '))
    [void]$sb.AppendLine(($sepParts -join '-+-'))

    foreach ($row in $taskRows) {
        $cells = @($row.taskId.PadRight($taskColWidth))
        foreach ($cand in $candidates) {
            $cell = $row.scores[$cand]
            $txt = if ($null -ne $cell) { $cell.display } else { 'n/a' }
            $cells += $txt.PadRight($candWidths[$cand])
        }
        [void]$sb.AppendLine(($cells -join ' | '))
    }

    [void]$sb.AppendLine(($sepParts -join '-+-'))
    $totCells = @('OVERALL'.PadRight($taskColWidth))
    foreach ($cand in $candidates) {
        $totCells += $overallCells[$cand].PadRight($candWidths[$cand])
    }
    [void]$sb.AppendLine(($totCells -join ' | '))

    if ($checkDeltas.Count -gt 0) {
        [void]$sb.AppendLine('')
        [void]$sb.AppendLine('Check Differences / Failures:')
        foreach ($d in $checkDeltas) {
            $pairs = @($d.outcomes.Keys | ForEach-Object {
                $flag = if ($d.outcomes[$_]) { 'PASS' } else { 'FAIL' }
                "${_}=${flag}"
            })
            [void]$sb.AppendLine("  [$($d.taskId)] $($d.checkId): $($pairs -join ', ')")
        }
    }

    return [pscustomobject]@{
        candidates     = @($candidates)
        tasks          = $sortedTasks
        taskRows       = @($taskRows)
        summary        = @($summary)
        leader         = $leader
        checkDeltas    = @($checkDeltas)
        scoreboardText = $sb.ToString().TrimEnd()
    }
}

function Format-AgentEvalGradeSummary {
    param([Parameter(Mandatory)][object]$Report)

    $sb = [System.Text.StringBuilder]::new()
    $verdict = if ($Report.passed) { 'PASS' } else { 'FAIL' }
    $label = if ([string]::IsNullOrWhiteSpace($Report.skillVersion)) {
        $Report.modelLabel
    } else {
        "$($Report.modelLabel) ($($Report.skillVersion))"
    }
    [void]$sb.AppendLine("[$verdict] $($Report.taskId) - $($Report.taskTitle)")
    [void]$sb.AppendLine("  Candidate : $label")
    [void]$sb.AppendLine("  Score     : $($Report.score)/$($Report.maxScore) ($($Report.scorePercent)%) | Checks: $($Report.passedChecks)/$($Report.totalChecks)")
    foreach ($c in $Report.checks) {
        $tag = if ($c.passed) { 'PASS' } else { 'FAIL' }
        [void]$sb.AppendLine("  [$tag] $($c.id) ($($c.earned)/$($c.weight)) - $($c.evidence)")
        foreach ($f in @($c.failures)) {
            [void]$sb.AppendLine("         -> $f")
        }
    }
    return $sb.ToString().TrimEnd()
}

if ($MyInvocation.InvocationName -ne '.') {
    if ($List) {
        $tasks = @(Get-AgentEvalTasks -TasksPath $TasksPath)
        if ($Json) {
            $tasks | ConvertTo-Json -Depth 6
        } else {
            Write-Host 'Available Golden Tasks:'
            foreach ($t in $tasks) {
                Write-Host ("  {0,-6} | {1,-14} | {2,-7} | {3,2} checks ({4,3} pts) | {5}" -f $t.id, $t.platform, $t.storyId, @($t.checks).Count, $t.maxScore, $t.title)
            }
        }
    } elseif ($CompareReports.Count -gt 0) {
        $cmp = Compare-AgentEvalReports -ReportPaths $CompareReports
        if ($Json) {
            $cmp | ConvertTo-Json -Depth 8
        } else {
            Write-Host $cmp.scoreboardText
        }
    } elseif (-not [string]::IsNullOrWhiteSpace($TaskId)) {
        if ([string]::IsNullOrWhiteSpace($SubmissionPath)) {
            throw 'Provide -SubmissionPath <dir> when grading a task with -TaskId.'
        }
        $rep = Invoke-AgentEvalTaskGrade `
            -TaskId $TaskId `
            -TasksPath $TasksPath `
            -SubmissionPath $SubmissionPath `
            -ModelLabel $ModelLabel `
            -SkillVersion $SkillVersion `
            -OutReport $OutReport
        if ($Json) {
            $rep | ConvertTo-Json -Depth 8
        } else {
            Write-Host (Format-AgentEvalGradeSummary -Report $rep)
        }
    } else {
        throw 'Specify -List, -TaskId <id> -SubmissionPath <dir>, or -CompareReports <r1.json>,<r2.json>.'
    }
}
