[CmdletBinding()]
param(
    [string]$AppName,
    [string]$ExeName,
    [string]$Reason,
    [string]$LastChecked,
    [string]$ModVersion,
    [ValidateSet("yes", "no", "y", "n", "")]
    [string]$Archive = "",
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

function Prompt-Required {
    param([string]$Label)
    while ($true) {
        $value = Read-Host $Label
        if ($null -ne $value) {
            $value = $value.Trim()
        }
        if (-not [string]::IsNullOrWhiteSpace($value)) {
            return $value
        }
        Write-Host "Value is required and cannot be empty. Please try again." -ForegroundColor Yellow
    }
}

function Prompt-WithDefault {
    param(
        [string]$Label,
        [string]$DefaultValue
    )
    $value = Read-Host "$Label (default: $DefaultValue)"
    if ($null -eq $value -or [string]::IsNullOrWhiteSpace($value)) {
        return $DefaultValue
    }
    return $value.Trim()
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
    if ($parts.Count -ne 5) {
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
        AppName     = $cells[0]
        ExeName     = $exeCell
        Reason      = $cells[2]
        LastChecked = $cells[3]
        ModVersion  = $cells[4]
    }
}

function Normalize-YesNo {
    param([string]$Choice)
    switch ($Choice.Trim().ToLowerInvariant()) {
        ""    { return $true }
        "y"   { return $true }
        "yes" { return $true }
        "n"   { return $false }
        "no"  { return $false }
        default { return $null }
    }
}

# 1. Require all 5 values (Last checked defaults to today)
if ([string]::IsNullOrWhiteSpace($AppName)) {
    $AppName = Prompt-Required "Application name"
} else {
    $AppName = $AppName.Trim()
}

if ([string]::IsNullOrWhiteSpace($ExeName)) {
    $ExeName = Prompt-Required "Exe name (e.g. App.exe)"
} else {
    $ExeName = $ExeName.Trim()
}

if ([string]::IsNullOrWhiteSpace($Reason)) {
    $Reason = Prompt-Required "Reason"
} else {
    $Reason = $Reason.Trim()
}

$today = (Get-Date).ToString("yyyy-MM-dd")
if ([string]::IsNullOrWhiteSpace($LastChecked)) {
    $LastChecked = Prompt-WithDefault -Label "Last checked" -DefaultValue $today
} else {
    $LastChecked = $LastChecked.Trim()
}

if ([string]::IsNullOrWhiteSpace($ModVersion)) {
    $ModVersion = Prompt-Required "Last tested on mod version"
} else {
    $ModVersion = $ModVersion.Trim()
}

# 2. Read README.md and normalize line endings to LF
$rawContent = [System.IO.File]::ReadAllText($ReadmePath, [System.Text.UTF8Encoding]::new($false))
$content = $rawContent -replace "`r`n", "`n"

# 3. Verify an exact match across all 5 table columns
$tableBlock = Extract-Block -Content $content -StartMarker "<!-- TABLE_START -->" -EndMarker "<!-- TABLE_END -->"
$tableLines = [System.Collections.Generic.List[string]]::new()
foreach ($line in ($tableBlock -split "`n")) {
    if (-not [string]::IsNullOrWhiteSpace($line)) {
        $tableLines.Add($line)
    }
}

$matchIndex = -1
$nearMatchMismatches = $null

for ($i = 2; $i -lt $tableLines.Count; $i++) {
    $parsed = Parse-MarkdownRow $tableLines[$i]
    if ($null -eq $parsed) {
        continue
    }

    $mismatches = @()
    if (-not $parsed.AppName.Equals($AppName, [System.StringComparison]::Ordinal))         { $mismatches += "Application name" }
    if (-not $parsed.ExeName.Equals($ExeName, [System.StringComparison]::Ordinal))         { $mismatches += "Exe name" }
    if (-not $parsed.Reason.Equals($Reason, [System.StringComparison]::Ordinal))           { $mismatches += "Reason" }
    if (-not $parsed.LastChecked.Equals($LastChecked, [System.StringComparison]::Ordinal)) { $mismatches += "Last checked" }
    if (-not $parsed.ModVersion.Equals($ModVersion, [System.StringComparison]::Ordinal))   { $mismatches += "Last tested on mod version" }

    if ($mismatches.Count -eq 0) {
        $matchIndex = $i
        break
    }

    if ($parsed.ExeName.Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
        $nearMatchMismatches = $mismatches
    }
}

if ($matchIndex -lt 0) {
    Write-Host ""
    Write-Host "Removal aborted: no table row matched all 5 values exactly." -ForegroundColor Red
    if ($null -ne $nearMatchMismatches) {
        Write-Host ("A row for '{0}' exists, but these field(s) did not match: {1}" -f $ExeName, ($nearMatchMismatches -join ", ")) -ForegroundColor Yellow
    }
    exit 1
}

# Ask whether to move the removed entry into Past Conflicts (Now Resolved)
$moveToResolved = $null
if (-not [string]::IsNullOrWhiteSpace($Archive)) {
    $moveToResolved = Normalize-YesNo $Archive
} else {
    while ($null -eq $moveToResolved) {
        $rawChoice = Read-Host "Move to 'Past Conflicts (Now Resolved)'? [Y/n] (default: Y)"
        $moveToResolved = Normalize-YesNo $rawChoice
        if ($null -eq $moveToResolved) {
            Write-Host "Please enter Y or N (or press Enter for Yes)." -ForegroundColor Yellow
        }
    }
}

# Remove matched table row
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
    if ($line -match "^\s*-\s*target:\s*(.+?)\s*$" -and $Matches[1].Trim().Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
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
    if ($trimmed -notlike '```*' -and $trimmed.Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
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

# 6. Optionally add to Past Conflicts (Now Resolved)
if ($moveToResolved) {
    $resolvedBlock = Extract-Block -Content $content -StartMarker "<!-- RESOLVED_TABLE_START -->" -EndMarker "<!-- RESOLVED_TABLE_END -->"
    $resolvedLines = [System.Collections.Generic.List[string]]::new()
    foreach ($line in ($resolvedBlock -split "`n")) {
        if (-not [string]::IsNullOrWhiteSpace($line)) {
            $resolvedLines.Add($line)
        }
    }

    $safeApp    = Escape-MarkdownCell $AppName
    $safeExe    = Escape-MarkdownCell $ExeName
    $safeReason = Escape-MarkdownCell $Reason
    $resolvedRow = "| $safeApp | ``$safeExe`` | $safeReason |"

    $updatedResolved = $false
    for ($i = 2; $i -lt $resolvedLines.Count; $i++) {
        if ($resolvedLines[$i] -match "^\|\s*(?:\\.|[^|])*?\s*\|\s*``?([^``|]+?)``?\s*\|") {
            if ($Matches[1].Trim().Equals($ExeName, [System.StringComparison]::OrdinalIgnoreCase)) {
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
}

# 7. Write updated README.md (UTF-8 without BOM)
[System.IO.File]::WriteAllText($ReadmePath, $content, [System.Text.UTF8Encoding]::new($false))

$removedSections = @("table")
if ($removedFromDark) { $removedSections += "DarkModeExcludeList" }
if ($removedFromProc) { $removedSections += "Custom Process Exclusion List" }

Write-Host ""
if ($moveToResolved) {
    Write-Host ("Removed '{0}' ({1}) from: {2}, and moved to Past Conflicts (Now Resolved)." -f $AppName, $ExeName, ($removedSections -join ", ")) -ForegroundColor Green
} else {
    Write-Host ("Removed '{0}' ({1}) from: {2}." -f $AppName, $ExeName, ($removedSections -join ", ")) -ForegroundColor Green
}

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

$commitMsg = if ($moveToResolved) {
    "Mark $AppName ($ExeName) as resolved"
} else {
    "Remove $AppName ($ExeName) from exclusions"
}

Invoke-Git @("add", "--", "README.md")
Invoke-Git @("commit", "-m", $commitMsg)

if ($NoPush) {
    Write-Host "Committed changes. Skipping push (-NoPush)." -ForegroundColor Cyan
    exit 0
}

Write-Host "Pushing to remote..." -ForegroundColor Cyan
Invoke-Git @("push")
Write-Host "Done! README.md updated and pushed." -ForegroundColor Green
