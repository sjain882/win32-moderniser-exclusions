[CmdletBinding()]
param(
    [Parameter(Position = 0)]
    [string]$ExeName,
    [switch]$NoPush,
    [switch]$NoCommit
)

Set-StrictMode -Version Latest
$ErrorActionPreference = "Stop"

$RepoDir = $PSScriptRoot
$ReadmePath = Join-Path $RepoDir "README.md"

if (-not (Test-Path -LiteralPath $ReadmePath)) {
    Write-Error "README.md not found at: $ReadmePath"
    exit 1
}

function Prompt-ExeName {
    while ($true) {
        $value = Read-Host "Exe name to archive (must include .exe)"
        if ($null -ne $value) {
            $value = $value.Trim()
        }
        if ([string]::IsNullOrWhiteSpace($value)) {
            Write-Host "Exe name cannot be empty. Please try again." -ForegroundColor Yellow
            continue
        }
        if (-not $value.EndsWith(".exe", [System.StringComparison]::OrdinalIgnoreCase) -or $value.Length -le 4) {
            Write-Host "Exe name must include '.exe' at the end (e.g. App.exe). Please try again." -ForegroundColor Yellow
            continue
        }
        return $value
    }
}

function Escape-MarkdownCell {
    param([string]$Text)
    $clean = ($Text -replace "[\r\n]+", " ").Trim()
    return ($clean -replace "\|", "\|")
}

function Extract-Block {
    param(
        [string]$Content,
        [string]$StartMarker,
        [string]$EndMarker
    )
    $pattern = "(?s)" + [regex]::Escape($StartMarker) + "\n(.*?)\n" + [regex]::Escape($EndMarker)
    $match = [regex]::Match($Content, $pattern)
    if (-not $match.Success) {
        throw "Could not find markers '$StartMarker' ... '$EndMarker' in README.md"
    }
    return $match.Groups[1].Value
}

function Update-Block {
    param(
        [string]$Content,
        [string]$StartMarker,
        [string]$EndMarker,
        [string]$NewInner
    )
    $pattern = "(?s)(" + [regex]::Escape($StartMarker) + "\n)(.*?)(\n" + [regex]::Escape($EndMarker) + ")"
    if ($Content -notmatch $pattern) {
        throw "Could not find markers '$StartMarker' ... '$EndMarker' in README.md"
    }
    return [regex]::Replace($Content, $pattern, {
        param($m)
        $m.Groups[1].Value + $NewInner + $m.Groups[3].Value
    }, 1)
}

function Parse-MarkdownRow {
    param([string]$Row)
    $trimmed = $Row.Trim()
    if (-not $trimmed.StartsWith("|") -or -not $trimmed.EndsWith("|")) {
        return $null
    }
    $inner = $trimmed.Substring(1, $trimmed.Length - 2)
    $parts = [regex]::Split($inner, "(?<!\\)\|")
    if ($parts.Count -lt 3) {
        return $null
    }
    $cells = @()
    foreach ($part in $parts) {
        $cells += ($part.Trim() -replace "\\\|", "|")
    }
    $exeCell = $cells[1]
    if ($exeCell.StartsWith('`') -and $exeCell.EndsWith('`') -and $exeCell.Length -ge 2) {
        $exeCell = $exeCell.Substring(1, $exeCell.Length - 2).Trim()
    }
    return [pscustomobject]@{
        AppName = $cells[0]
        ExeName = $exeCell
        Reason  = $cells[2]
    }
}

# 1. Require exe name including .exe at the end
if ([string]::IsNullOrWhiteSpace($ExeName)) {
    $ExeName = Prompt-ExeName
} else {
    $ExeName = $ExeName.Trim()
    if (-not $ExeName.EndsWith(".exe", [System.StringComparison]::OrdinalIgnoreCase) -or $ExeName.Length -le 4) {
        Write-Host "Error: Exe name must include '.exe' at the end (e.g. App.exe)." -ForegroundColor Red
        exit 1
    }
}

# 2. Read README.md and normalize line endings to LF
$rawContent = [System.IO.File]::ReadAllText($ReadmePath, [System.Text.UTF8Encoding]::new($false))
$content = $rawContent -replace "`r`n", "`n"

# 3. Locate matching row in active table
$tableBlock = Extract-Block -Content $content -StartMarker "<!-- TABLE_START -->" -EndMarker "<!-- TABLE_END -->"
$tableLines = [System.Collections.Generic.List[string]]::new()
foreach ($line in ($tableBlock -split "`n")) {
    if (-not [string]::IsNullOrWhiteSpace($line)) {
        $tableLines.Add($line)
    }
}

$matchIndex = -1
$matchedRow = $null

for ($i = 2; $i -lt $tableLines.Count; $i++) {
    $parsed = Parse-MarkdownRow $tableLines[$i]
    if ($null -eq $parsed) {
        continue
    }
    if ($parsed.ExeName.Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
        $matchIndex = $i
        $matchedRow = $parsed
        break
    }
}

if ($matchIndex -lt 0) {
    Write-Host ""
    Write-Host "No active exclusion found for '$ExeName' in README.md." -ForegroundColor Red
    exit 1
}

$appName = $matchedRow.AppName
$canonicalExe = $matchedRow.ExeName
$reason = $matchedRow.Reason

# Remove matched row from active table
$tableLines.RemoveAt($matchIndex)
$content = Update-Block -Content $content `
    -StartMarker "<!-- TABLE_START -->" `
    -EndMarker "<!-- TABLE_END -->" `
    -NewInner ($tableLines -join "`n")

# 4. Remove from DarkModeExcludeList if present
$darkBlock = Extract-Block -Content $content -StartMarker "<!-- DARK_MODE_LIST_START -->" -EndMarker "<!-- DARK_MODE_LIST_END -->"
$darkLines = [System.Collections.Generic.List[string]]::new()
$removedFromDark = $false
foreach ($line in ($darkBlock -split "`n")) {
    if ($line -match "^\s*-\s*target:\s*(.+?)\s*$" -and $Matches[1].Trim().Equals($canonicalExe, [System.StringComparison]::OrdinalIgnoreCase)) {
        $removedFromDark = $true
        continue
    }
    $darkLines.Add($line)
}
if ($removedFromDark) {
    $content = Update-Block -Content $content `
        -StartMarker "<!-- DARK_MODE_LIST_START -->" `
        -EndMarker "<!-- DARK_MODE_LIST_END -->" `
        -NewInner ($darkLines -join "`n")
}

# 5. Remove from Custom Process Exclusion List if present
$procBlock = Extract-Block -Content $content -StartMarker "<!-- PROCESS_LIST_START -->" -EndMarker "<!-- PROCESS_LIST_END -->"
$procLines = [System.Collections.Generic.List[string]]::new()
$removedFromProc = $false
foreach ($line in ($procBlock -split "`n")) {
    $trimmed = $line.Trim()
    if ($trimmed -notlike '```*' -and $trimmed.Equals($canonicalExe, [System.StringComparison]::OrdinalIgnoreCase)) {
        $removedFromProc = $true
        continue
    }
    $procLines.Add($line)
}
if ($removedFromProc) {
    $content = Update-Block -Content $content `
        -StartMarker "<!-- PROCESS_LIST_START -->" `
        -EndMarker "<!-- PROCESS_LIST_END -->" `
        -NewInner ($procLines -join "`n")
}

# 6. Add/update row in Past Issues (Now Resolved) table (3 columns only)
$resolvedBlock = Extract-Block -Content $content -StartMarker "<!-- RESOLVED_TABLE_START -->" -EndMarker "<!-- RESOLVED_TABLE_END -->"
$resolvedLines = [System.Collections.Generic.List[string]]::new()
foreach ($line in ($resolvedBlock -split "`n")) {
    if (-not [string]::IsNullOrWhiteSpace($line)) {
        $resolvedLines.Add($line)
    }
}

$safeApp     = Escape-MarkdownCell $appName
$safeExe     = Escape-MarkdownCell $canonicalExe
$safeReason  = Escape-MarkdownCell $reason
$resolvedRow = "| $safeApp | ``$safeExe`` | $safeReason |"

$updatedResolved = $false
for ($i = 2; $i -lt $resolvedLines.Count; $i++) {
    if ($resolvedLines[$i] -match "^\|\s*(?:\\.|[^|])*?\s*\|\s*``?([^``|]+?)``?\s*\|") {
        if ($Matches[1].Trim().Equals($canonicalExe, [System.StringComparison]::OrdinalIgnoreCase)) {
            $resolvedLines[$i] = $resolvedRow
            $updatedResolved = $true
            break
        }
    }
}

if (-not $updatedResolved) {
    $resolvedLines.Add($resolvedRow)
}

$content = Update-Block -Content $content `
    -StartMarker "<!-- RESOLVED_TABLE_START -->" `
    -EndMarker "<!-- RESOLVED_TABLE_END -->" `
    -NewInner ($resolvedLines -join "`n")

# 7. Write updated README.md (UTF-8 without BOM)
[System.IO.File]::WriteAllText($ReadmePath, $content, [System.Text.UTF8Encoding]::new($false))

Write-Host ""
Write-Host "Archived '$appName' ($canonicalExe) to Past Issues (Now Resolved)." -ForegroundColor Green

if ($NoCommit) {
    Write-Host "Skipping git commit and push (-NoCommit)." -ForegroundColor Cyan
    exit 0
}

# 8. Commit and push automatically
function Invoke-Git {
    param([string[]]$GitArgs)
    & git -C $RepoDir @GitArgs
    if ($LASTEXITCODE -ne 0) {
        throw "git $($GitArgs -join ' ') failed with exit code $LASTEXITCODE"
    }
}

$status = & git -C $RepoDir status --porcelain -- README.md
if ($LASTEXITCODE -ne 0) {
    throw "Failed to check git status in $RepoDir. Is this a git repository?"
}

if ([string]::IsNullOrWhiteSpace(($status -join ""))) {
    Write-Host "No changes to README.md; skipping commit and push." -ForegroundColor Yellow
    exit 0
}

$commitMsg = "Archive $appName ($canonicalExe) to past issues"

Invoke-Git @("add", "--", "README.md")
Invoke-Git @("commit", "-m", $commitMsg)

if ($NoPush) {
    Write-Host "Committed changes. Skipping push (-NoPush)." -ForegroundColor Cyan
    exit 0
}

Write-Host "Pushing to remote..." -ForegroundColor Cyan
Invoke-Git @("push")
Write-Host "Done! README.md updated and pushed." -ForegroundColor Green
